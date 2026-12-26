package plugins

import (
	"fmt"

	"github.com/duxlabs-dev/dux-go/ipc"
	"github.com/duxlabs-dev/dux-shell/core/internal/plugins"
)

func HandleList(conn *ipc.ConnWriter, req ipc.Request) {
	registry, err := plugins.NewRegistry()
	if err != nil {
		conn.RespondError(req.ID, fmt.Sprintf("failed to create registry: %v", err))
		return
	}

	refresh := req.GetOr[bool]("refresh", false)
	if refresh {
		_ = registry.Refresh()
	}
	pluginList, err := registry.List()
	if err != nil {
		conn.RespondError(req.ID, fmt.Sprintf("failed to list plugins: %v", err))
		return
	}

	manager, err := plugins.NewManager()
	if err != nil {
		conn.RespondError(req.ID, fmt.Sprintf("failed to create manager: %v", err))
		return
	}

	var feedback map[string]plugins.Feedback
	if len(pluginList) > 0 {
		feedback = plugins.FetchFeedback(refresh)
	}

	isInstalled := manager.InstalledChecker()
	result := make([]PluginInfo, len(pluginList))
	for i, p := range pluginList {
		info := pluginInfoFromPlugin(p)
		info.Installed = isInstalled(p)
		applyFeedback(&info, feedback[p.ID])
		result[i] = info
	}

	conn.Respond(req.ID, result)
}
