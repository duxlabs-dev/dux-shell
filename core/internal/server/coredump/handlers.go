package coredump

import (
	"context"
	"fmt"

	"github.com/duxlabs-dev/dux-go/ipc"
	"github.com/duxlabs-dev/dux-go/ipc/params"
	"github.com/duxlabs-dev/dux-shell/core/internal/server/models"
)

func HandleRequest(ctx context.Context, conn *ipc.ConnWriter, req ipc.Request, manager *Manager) {
	switch req.Method {
	case "coredump.getState":
		conn.Respond(req.ID, manager.GetState())
	case "coredump.dismiss":
		if err := manager.Dismiss(params.StringOpt(req.Params, "id", "")); err != nil {
			conn.RespondError(req.ID, err.Error())
			return
		}
		conn.Respond(req.ID, models.SuccessResult{Success: true, Message: "crash dismissed"})
	case "coredump.getHistory":
		history, err := manager.History(ctx)
		if err != nil {
			conn.RespondError(req.ID, err.Error())
			return
		}
		conn.Respond(req.ID, history)
	case "coredump.getIssueTracker":
		program, err := params.String(req.Params, "program")
		if err != nil {
			conn.RespondError(req.ID, err.Error())
			return
		}
		conn.Respond(req.ID, IssueTracker{URL: findIssueURL(dataDirs(), program, params.StringOpt(req.Params, "desktopId", ""))})
	case "coredump.getSymbols":
		id, err := params.String(req.Params, "id")
		if err != nil {
			conn.RespondError(req.ID, err.Error())
			return
		}
		symbols, err := manager.Symbols(ctx, id)
		if err != nil {
			conn.RespondError(req.ID, err.Error())
			return
		}
		conn.Respond(req.ID, symbols)
	case "coredump.cancelSymbols":
		manager.CancelSymbols()
		conn.Respond(req.ID, models.SuccessResult{Success: true, Message: "symbol lookup cancelled"})
	case "coredump.cancelReport":
		manager.CancelReport()
		conn.Respond(req.ID, models.SuccessResult{Success: true, Message: "report cancelled"})
	case "coredump.getReport":
		id, err := params.String(req.Params, "id")
		if err != nil {
			conn.RespondError(req.ID, err.Error())
			return
		}
		report, err := manager.Report(ctx, id)
		if err != nil {
			conn.RespondError(req.ID, err.Error())
			return
		}
		conn.Respond(req.ID, report)
	default:
		conn.RespondError(req.ID, fmt.Sprintf("unknown method: %s", req.Method))
	}
}
