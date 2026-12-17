package coredump

type Crash struct {
	ID   string `json:"id"`
	Exe  string `json:"exe,omitempty"`
	Comm string `json:"comm"`
	PID  int    `json:"pid"`
	// Signal is 0 when systemd-coredump left no metadata on the file.
	Signal     int    `json:"signal"`
	SignalName string `json:"signalName,omitempty"`
	Timestamp  int64  `json:"timestamp"`
	Count      int    `json:"count"`
}

type State struct {
	Crashes []Crash `json:"crashes"`
}

type History struct {
	Crashes []Crash `json:"crashes"`
}

type IssueTracker struct {
	URL string `json:"url"`
}

type Report struct {
	Report string `json:"report"`
}
