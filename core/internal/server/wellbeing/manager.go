package wellbeing

import (
	"fmt"
	"maps"
	"slices"
	"time"

	"github.com/duxlabs-dev/dux-shell/core/internal/log"
	"github.com/duxlabs-dev/dux-shell/core/internal/server/localtime"
	bolt "go.etcd.io/bbolt"
)

func NewManager() (*Manager, error) {
	return newManager(DBPath(), localtime.Now)
}

func newManager(path string, now func() time.Time) (*Manager, error) {
	db, err := openDB(path)
	if err != nil {
		return nil, err
	}
	m := &Manager{
		db:       db,
		now:      now,
		wake:     make(chan struct{}, 1),
		stopChan: make(chan struct{}),
		limits:   Limits{Apps: map[string]int64{}},
		pending:  map[string]map[string]int64{},
	}
	m.cur = segment{Since: now().Unix()}
	err = m.dbView(func(tx *bolt.Tx) error {
		readMeta(tx.Bucket(bucketMeta), keyAlerted, &m.alerted)
		return nil
	})
	if err != nil {
		db.Close()
		return nil, err
	}
	m.wg.Go(m.run)
	return m, nil
}

func (m *Manager) Close() {
	close(m.stopChan)
	m.wg.Wait()
	m.subscribers.Close()
	m.db.Close()
}

func (m *Manager) Subscribe(id string) chan State {
	return m.subscribers.Subscribe(id)
}

// The shell is the only source of focus and idle state, so when its last
// subscription drops the open segment ends instead of counting forever.
func (m *Manager) Unsubscribe(id string, ch chan State) {
	if !m.subscribers.Unsubscribe(id, ch) {
		return
	}
	if m.subscribers.Len() > 0 {
		return
	}
	m.mu.Lock()
	defer m.mu.Unlock()
	m.setSegmentLocked("", false)
}

// Snapshot opens every subscription; Resync asks the shell to push its state again.
func (m *Manager) Snapshot() State {
	state := m.GetState()
	state.Resync = true
	return state
}

func (m *Manager) GetState() State {
	m.mu.Lock()
	defer m.mu.Unlock()
	return State{Today: m.summaryLocked(1)[0]}
}

func (m *Manager) Summary(days int) []DayUsage {
	m.mu.Lock()
	defer m.mu.Unlock()
	return m.summaryLocked(days)
}

func (m *Manager) SetState(appID string, active bool, seq int64) {
	m.mu.Lock()
	defer m.mu.Unlock()
	if seq != 0 && seq <= m.seq {
		return
	}
	if seq != 0 {
		m.seq = seq
	}
	m.setSegmentLocked(appID, active)
}

func (m *Manager) setSegmentLocked(appID string, active bool) {
	if m.cur.AppID == appID && m.cur.Active == active {
		return
	}
	now := m.now()
	m.creditLocked(now)
	if !active {
		m.commitPendingLocked(now)
	}
	m.cur = segment{AppID: appID, Active: active, Since: now.Unix()}
	select {
	case m.wake <- struct{}{}:
	default:
	}
}

func (m *Manager) SetLimits(limits Limits) {
	m.mu.Lock()
	defer m.mu.Unlock()
	if limits.Apps == nil {
		limits.Apps = map[string]int64{}
	}
	previous, hadLimits := m.limits, m.limitsSet
	m.limits, m.limitsSet = limits, true
	if !hadLimits {
		return
	}
	var keep []string
	for _, key := range m.alerted.Keys {
		if limitFor(key, previous) == limitFor(key, limits) {
			keep = append(keep, key)
		}
	}
	if len(keep) == len(m.alerted.Keys) {
		return
	}
	m.alerted.Keys = keep
	m.writeAlertedLocked()
}

func limitFor(key string, limits Limits) int64 {
	if key == "daily" {
		return limits.Daily
	}
	return limits.Apps[key[len("app:"):]]
}

func (m *Manager) Clear() {
	m.mu.Lock()
	defer m.mu.Unlock()
	m.cur.Since = m.now().Unix()
	m.alerted = alertRecord{}
	clear(m.pending)
	err := m.dbUpdate(func(tx *bolt.Tx) error {
		if err := tx.DeleteBucket(bucketDays); err != nil {
			return err
		}
		if _, err := tx.CreateBucket(bucketDays); err != nil {
			return err
		}
		return tx.Bucket(bucketMeta).Delete(keyAlerted)
	})
	if err != nil {
		log.Warnf("Wellbeing: clear failed: %v", err)
	}
	m.publish(State{Today: m.summaryLocked(1)[0]})
}

func (m *Manager) LogBreak(outcome string) error {
	m.mu.Lock()
	defer m.mu.Unlock()
	now := m.now()
	return m.dbUpdate(func(tx *bolt.Tx) error {
		bucket := tx.Bucket(bucketBreaks)
		counts := readBreaks(bucket, now.Format(dateLayout))
		switch outcome {
		case "completed":
			counts.Completed++
		case "skipped":
			counts.Skipped++
		case "snoozed":
			counts.Snoozed++
		default:
			return fmt.Errorf("unknown break outcome: %s", outcome)
		}
		if err := writeBreaks(bucket, counts); err != nil {
			return err
		}
		return pruneDays(bucket, now.AddDate(0, 0, -retentionDays).Format(dateLayout))
	})
}

func (m *Manager) BreakSummary(days int) []BreakCounts {
	m.mu.Lock()
	defer m.mu.Unlock()
	now := m.now()
	days = max(1, days)
	result := make([]BreakCounts, days)
	err := m.dbView(func(tx *bolt.Tx) error {
		bucket := tx.Bucket(bucketBreaks)
		for i := range days {
			result[i] = readBreaks(bucket, now.AddDate(0, 0, i-days+1).Format(dateLayout))
		}
		return nil
	})
	if err != nil {
		log.Warnf("Wellbeing: break summary read failed: %v", err)
	}
	return result
}

func (m *Manager) ClearBreaks() {
	m.mu.Lock()
	defer m.mu.Unlock()
	err := m.dbUpdate(func(tx *bolt.Tx) error {
		if err := tx.DeleteBucket(bucketBreaks); err != nil {
			return err
		}
		_, err := tx.CreateBucket(bucketBreaks)
		return err
	})
	if err != nil {
		log.Warnf("Wellbeing: break stats clear failed: %v", err)
	}
}

func (m *Manager) Flush() {
	m.mu.Lock()
	defer m.mu.Unlock()
	now := m.now()
	m.creditLocked(now)
	m.commitPendingLocked(now)
}

func (m *Manager) run() {
	timer := time.NewTimer(flushInterval)
	timer.Stop()
	running := false
	for {
		m.mu.Lock()
		active := m.cur.Active
		m.mu.Unlock()
		switch {
		case active && !running:
			timer.Reset(flushInterval)
			running = true
		case !active && running:
			timer.Stop()
			running = false
		}
		select {
		case <-m.stopChan:
			timer.Stop()
			m.Flush()
			return
		case <-m.wake:
		case <-timer.C:
			running = false
			m.Flush()
		}
	}
}

// splitCredit hands out the segment's seconds per local calendar day.
func splitCredit(seg segment, now time.Time, fn func(date string, seconds int64)) {
	if !seg.Active {
		return
	}
	gap := now.Unix() - seg.Since
	if gap <= 0 || gap > int64(maxCreditGap/time.Second) {
		return
	}
	cursor := time.Unix(seg.Since, 0).In(now.Location())
	for {
		dayEnd := time.Date(cursor.Year(), cursor.Month(), cursor.Day()+1, 0, 0, 0, 0, cursor.Location())
		if !dayEnd.Before(now) {
			fn(cursor.Format(dateLayout), now.Unix()-cursor.Unix())
			return
		}
		fn(cursor.Format(dateLayout), dayEnd.Unix()-cursor.Unix())
		cursor = dayEnd
	}
}

func (m *Manager) creditLocked(now time.Time) {
	seg := m.cur
	m.cur.Since = now.Unix()
	credited := ""
	splitCredit(seg, now, func(date string, seconds int64) {
		if m.pending[date] == nil {
			m.pending[date] = map[string]int64{}
		}
		m.pending[date][seg.AppID] += seconds
		credited = date
	})
	if credited == "" {
		return
	}
	var today DayUsage
	err := m.dbView(func(tx *bolt.Tx) error {
		today = m.dayWithPendingLocked(tx.Bucket(bucketDays), credited)
		return nil
	})
	if err != nil {
		log.Warnf("Wellbeing: usage read failed: %v", err)
		return
	}
	events := m.crossedLimitsLocked(today)
	if len(events) == 0 {
		m.publish(State{Today: today})
		return
	}
	for i := range events {
		m.publish(State{Today: today, Limit: &events[i]})
	}
}

func (m *Manager) commitPendingLocked(now time.Time) {
	if len(m.pending) == 0 {
		return
	}
	err := m.dbUpdate(func(tx *bolt.Tx) error {
		days := tx.Bucket(bucketDays)
		for date := range m.pending {
			if err := writeDay(days, m.dayWithPendingLocked(days, date)); err != nil {
				return err
			}
		}
		return pruneDays(days, now.AddDate(0, 0, -retentionDays).Format(dateLayout))
	})
	if err != nil {
		log.Warnf("Wellbeing: commit failed: %v", err)
		return
	}
	clear(m.pending)
}

func (m *Manager) dayWithPendingLocked(days *bolt.Bucket, date string) DayUsage {
	day := readDay(days, date)
	for appID, seconds := range m.pending[date] {
		day.credit(appID, seconds)
	}
	return day
}

func (m *Manager) crossedLimitsLocked(today DayUsage) []LimitEvent {
	if m.alerted.Date != today.Date {
		m.alerted = alertRecord{Date: today.Date}
	}
	var events []LimitEvent
	if m.limits.Daily > 0 && today.Active >= m.limits.Daily && !slices.Contains(m.alerted.Keys, "daily") {
		m.alerted.Keys = append(m.alerted.Keys, "daily")
		events = append(events, LimitEvent{Kind: "daily", Used: today.Active, Limit: m.limits.Daily})
	}
	for _, appID := range slices.Sorted(maps.Keys(m.limits.Apps)) {
		limit := m.limits.Apps[appID]
		used := today.Apps[appID]
		key := "app:" + appID
		if limit <= 0 || used < limit || slices.Contains(m.alerted.Keys, key) {
			continue
		}
		m.alerted.Keys = append(m.alerted.Keys, key)
		events = append(events, LimitEvent{Kind: "app", AppID: appID, Used: used, Limit: limit})
	}
	if len(events) > 0 {
		m.writeAlertedLocked()
	}
	return events
}

func (m *Manager) writeAlertedLocked() {
	err := m.dbUpdate(func(tx *bolt.Tx) error {
		return writeMeta(tx.Bucket(bucketMeta), keyAlerted, m.alerted)
	})
	if err != nil {
		log.Warnf("Wellbeing: alert record write failed: %v", err)
	}
}

func (m *Manager) summaryLocked(days int) []DayUsage {
	now := m.now()
	days = max(1, days)
	result := make([]DayUsage, days)
	index := map[string]int{}
	for i := range days {
		date := now.AddDate(0, 0, i-days+1).Format(dateLayout)
		result[i] = DayUsage{Date: date, Apps: map[string]int64{}}
		index[date] = i
	}
	err := m.dbView(func(tx *bolt.Tx) error {
		bucket := tx.Bucket(bucketDays)
		for date, i := range index {
			result[i] = m.dayWithPendingLocked(bucket, date)
		}
		return nil
	})
	if err != nil {
		log.Warnf("Wellbeing: summary read failed: %v", err)
	}
	splitCredit(m.cur, now, func(date string, seconds int64) {
		i, ok := index[date]
		if !ok {
			return
		}
		result[i].credit(m.cur.AppID, seconds)
	})
	return result
}

func (m *Manager) publish(state State) {
	m.subscribers.Publish(state)
}
