package plugins

import (
	"fmt"
	"sync"

	"github.com/duxlabs-dev/dux-go/ipc"
	"github.com/duxlabs-dev/dux-shell/core/internal/plugins"
	"github.com/spf13/afero"
)

func HandleListInstalled(conn *ipc.ConnWriter, req ipc.Request) {
	handleListInstalled(conn, req, afero.NewOsFs())
}

func handleListInstalled(conn *ipc.ConnWriter, req ipc.Request, fs afero.Fs) {
	manager, err := plugins.NewManagerWithFs(fs)
	if err != nil {
		conn.RespondError(req.ID, fmt.Sprintf("failed to create manager: %v", err))
		return
	}

	installedNames, err := manager.ListInstalled()
	if err != nil {
		conn.RespondError(req.ID, fmt.Sprintf("failed to list installed plugins: %v", err))
		return
	}
	if len(installedNames) == 0 {
		_ = manager.EnsureLockfile()
		conn.Respond(req.ID, []PluginInfo{})
		return
	}

	registry, err := plugins.NewRegistryWithFs(fs)
	if err != nil {
		conn.RespondError(req.ID, fmt.Sprintf("failed to create registry: %v", err))
		return
	}

	allPlugins, err := registry.List()
	if err != nil {
		conn.RespondError(req.ID, fmt.Sprintf("failed to list plugins: %v", err))
		return
	}

	pluginMap := make(map[string]plugins.Plugin)
	for _, p := range allPlugins {
		pluginMap[p.ID] = p
	}

	checks := checkUpdates(manager, installedNames, pluginMap, allPlugins)

	result := make([]PluginInfo, 0, len(installedNames))
	for i, id := range installedNames {
		if plugin, ok := pluginMap[id]; ok {
			info := pluginInfoFromPlugin(plugin)
			info.DiffURL = plugin.Repo
			check := checks[i]
			if check.err != nil {
				info.UpdateError = check.err.Error()
				result = append(result, info)
				continue
			}
			info.HasUpdate = check.hasUpdate
			info.DiffURL = check.diffURL
			result = append(result, info)
		} else {
			result = append(result, PluginInfo{
				ID:   id,
				Name: id,
				Note: "not in registry",
			})
		}
	}

	SortPluginInfoByFirstParty(result)

	conn.Respond(req.ID, result)
}

type updateCheck struct {
	hasUpdate bool
	diffURL   string
	err       error
}

const updateCheckWorkers = 8

// Each check is a remote ls-remote, so they run concurrently; the lockfile is
// created up front so the workers only read it.
func checkUpdates(manager *plugins.Manager, ids []string, known map[string]plugins.Plugin, listed []plugins.Plugin) []updateCheck {
	_ = manager.EnsureLockfile()
	checks := make([]updateCheck, len(ids))
	sem := make(chan struct{}, updateCheckWorkers)
	var wg sync.WaitGroup
	for i, id := range ids {
		if _, ok := known[id]; !ok {
			continue
		}
		wg.Add(1)
		go func() {
			defer wg.Done()
			sem <- struct{}{}
			defer func() { <-sem }()
			hasUpdate, diffURL, err := manager.HasUpdates(id, listed)
			checks[i] = updateCheck{hasUpdate: hasUpdate, diffURL: diffURL, err: err}
		}()
	}
	wg.Wait()
	return checks
}
