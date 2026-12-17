package locale

import (
	"fmt"

	"github.com/duxlabs-dev/dux-go/ipc"
	"github.com/duxlabs-dev/dux-shell/core/internal/server/models"
)

func HandleRequest(conn *ipc.ConnWriter, req ipc.Request, m *Manager) {
	switch req.Method {
	case "locale.getState":
		conn.Respond(req.ID, m.GetState())
	case "locale.listLocales":
		handleListLocales(conn, req, m)
	case "locale.setLocale":
		handleSetLocale(conn, req, m)
	case "locale.subscribe":
		models.StreamSubscription(conn, req, m, fmt.Sprintf("client-%p", conn), false)
	default:
		conn.RespondError(req.ID, "unknown method: "+req.Method)
	}
}

func handleListLocales(conn *ipc.ConnWriter, req ipc.Request, m *Manager) {
	locales, err := m.ListLocales()
	if err != nil {
		conn.RespondError(req.ID, err.Error())
		return
	}
	conn.Respond(req.ID, locales)
}

func handleSetLocale(conn *ipc.ConnWriter, req ipc.Request, m *Manager) {
	raw, ok := req.Params["locale"].(map[string]any)
	if !ok {
		conn.RespondError(req.ID, "locale must be an object")
		return
	}
	vars := make(map[string]string, len(raw))
	for k, v := range raw {
		s, ok := v.(string)
		if !ok {
			conn.RespondError(req.ID, fmt.Sprintf("%s must be a string", k))
			return
		}
		vars[k] = s
	}
	if err := m.SetLocale(vars); err != nil {
		conn.RespondError(req.ID, err.Error())
		return
	}
	conn.Respond(req.ID, models.SuccessResult{Success: true})
}
