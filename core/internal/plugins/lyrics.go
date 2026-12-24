package plugins

import "github.com/duxlabs-dev/dux-shell/core/internal/utils"

type LyricsProvider struct {
	Command string
	Name    string
	URL     string
}

func (p *LyricsProvider) UnmarshalJSON(data []byte) error {
	return utils.UnmarshalExact(data, map[string]any{
		"command": &p.Command,
		"name":    &p.Name,
		"url":     &p.URL,
	})
}

// LyricsProvider reads an installed plugin's lyrics block, with Command made absolute.
func (m *Manager) LyricsProvider(pluginID string) (LyricsProvider, bool) {
	path, err := m.findInstalledPath(pluginID)
	if err != nil || path == "" {
		return LyricsProvider{}, false
	}
	manifest := m.getPluginManifest(path)
	if manifest == nil || manifest.confined() || manifest.Lyrics == nil || manifest.Lyrics.Command == "" {
		return LyricsProvider{}, false
	}
	provider := *manifest.Lyrics
	command, ok := providerCommand(path, provider.Command)
	if !ok {
		return LyricsProvider{}, false
	}
	provider.Command = command
	if provider.Name == "" {
		provider.Name = manifest.Name
	}
	return provider, true
}
