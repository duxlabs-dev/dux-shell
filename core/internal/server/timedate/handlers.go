package timedate

import (
	"fmt"

	"github.com/duxlabs-dev/dux-go/ipc"
	"github.com/duxlabs-dev/dux-go/ipc/params"
	"github.com/duxlabs-dev/dux-shell/core/internal/server/models"
)

func HandleRequest(conn *ipc.ConnWriter, req ipc.Request, m *Manager) {
	switch req.Method {
	case "timedate.getState":
		conn.Respond(req.ID, m.GetState())
	case "timedate.listTimezones":
		handleListTimezones(conn, req, m)
	case "timedate.setTimezone":
		handleSetTimezone(conn, req, m)
	case "timedate.setTime":
		handleSetTime(conn, req, m)
	case "timedate.setNTP":
		handleSetNTP(conn, req, m)
	case "timedate.subscribe":
		models.StreamSubscription(conn, req, m, fmt.Sprintf("client-%p", conn), false)
	default:
		conn.RespondError(req.ID, "unknown method: "+req.Method)
	}
}

func handleListTimezones(conn *ipc.ConnWriter, req ipc.Request, m *Manager) {
	zones, err := m.ListTimezones()
	if err != nil {
		conn.RespondError(req.ID, err.Error())
		return
	}
	conn.Respond(req.ID, zones)
}

func handleSetTimezone(conn *ipc.ConnWriter, req ipc.Request, m *Manager) {
	tz, err := params.StringNonEmpty(req.Params, "timezone")
	if err != nil {
		conn.RespondError(req.ID, err.Error())
		return
	}
	if err := m.SetTimezone(tz, params.BoolOpt(req.Params, "interactive", true)); err != nil {
		conn.RespondError(req.ID, err.Error())
		return
	}
	conn.Respond(req.ID, models.SuccessResult{Success: true})
}

func parseUsec(p map[string]any) (int64, error) {
	usec, err := params.Float(p, "usec")
	if err != nil {
		return 0, err
	}
	if usec <= 0 {
		return 0, fmt.Errorf("invalid 'usec' parameter")
	}
	return int64(usec), nil
}

func handleSetTime(conn *ipc.ConnWriter, req ipc.Request, m *Manager) {
	usec, err := parseUsec(req.Params)
	if err != nil {
		conn.RespondError(req.ID, err.Error())
		return
	}
	if err := m.SetTime(usec); err != nil {
		conn.RespondError(req.ID, err.Error())
		return
	}
	conn.Respond(req.ID, models.SuccessResult{Success: true})
}

func handleSetNTP(conn *ipc.ConnWriter, req ipc.Request, m *Manager) {
	enabled, err := params.Bool(req.Params, "enabled")
	if err != nil {
		conn.RespondError(req.ID, err.Error())
		return
	}
	if err := m.SetNTP(enabled); err != nil {
		conn.RespondError(req.ID, err.Error())
		return
	}
	conn.Respond(req.ID, models.SuccessResult{Success: true})
}
