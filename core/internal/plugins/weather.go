package plugins

import "github.com/duxlabs-dev/dux-shell/core/internal/utils"

type WeatherProvider struct {
	Command string
	Name    string
	URL     string
}

func (p *WeatherProvider) UnmarshalJSON(data []byte) error {
	return utils.UnmarshalExact(data, map[string]any{
		"command": &p.Command,
		"name":    &p.Name,
		"url":     &p.URL,
	})
}

// WeatherProvider reads an installed plugin's weather block, with Command made absolute.
func (m *Manager) WeatherProvider(pluginID string) (WeatherProvider, bool) {
	path, err := m.findInstalledPath(pluginID)
	if err != nil || path == "" {
		return WeatherProvider{}, false
	}
	manifest := m.getPluginManifest(path)
	if manifest == nil || manifest.confined() || manifest.Weather == nil || manifest.Weather.Command == "" {
		return WeatherProvider{}, false
	}
	provider := *manifest.Weather
	command, ok := providerCommand(path, provider.Command)
	if !ok {
		return WeatherProvider{}, false
	}
	provider.Command = command
	if provider.Name == "" {
		provider.Name = manifest.Name
	}
	return provider, true
}
