package plugins

import "slices"

// Each Dux app other than the shell has its own registry folder, which releases that only read
// plugins/ never see, so they cannot install an app's plugin into the shell.
type App struct {
	// ID is the capability the store tags the app's entries with and routes installs by.
	ID          string
	Name        string
	RegistryDir string
	// ConfigDir sits under the user config dir and holds plugins/ and plugins.lock.json.
	ConfigDir string
	SystemDir string
}

var Apps = []App{
	{
		ID:          "dux-edit",
		Name:        "Dux Edit",
		RegistryDir: "edit/plugins",
		ConfigDir:   "dux/edit",
		SystemDir:   "/usr/share/dux/edit/plugins",
	},
}

func AppFor(plugin Plugin) *App {
	for i := range Apps {
		if slices.Contains(plugin.Capabilities, Apps[i].ID) {
			return &Apps[i]
		}
	}
	return nil
}

func withoutAppIDs(capabilities []string) []string {
	return slices.DeleteFunc(capabilities, func(capability string) bool {
		return slices.ContainsFunc(Apps, func(app App) bool { return app.ID == capability })
	})
}
