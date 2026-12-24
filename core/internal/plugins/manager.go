package plugins

import (
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"slices"
	"strings"

	"github.com/duxlabs-dev/dux-shell/core/internal/log"
	"github.com/duxlabs-dev/dux-shell/core/internal/utils"
	"github.com/spf13/afero"
)

const systemPluginsDir = "/etc/xdg/quickshell/dms-plugins"

// ErrNotManaged is a hand-placed plugin in another app's folder, which is left alone.
var ErrNotManaged = errors.New("plugin was not installed by dms")

type Manager struct {
	fs         afero.Fs
	pluginsDir string
	lockPath   string
	systemDir  string
	gitClient  GitClient
	app        *App // nil for the shell
	apps       []*Manager
}

type installed struct {
	scope *Manager
	path  string
	id    string // from the manifest, empty without one
	name  string
}

func (i installed) key() string {
	if i.id != "" {
		return i.id
	}
	return filepath.Base(i.path)
}

func NewManager() (*Manager, error) {
	return NewManagerWithFs(afero.NewOsFs())
}

func NewManagerWithFs(fs afero.Fs) (*Manager, error) {
	configDir, err := os.UserConfigDir()
	if err != nil {
		return nil, fmt.Errorf("failed to get user config dir: %w", err)
	}
	gitClient := &realGitClient{}
	m := &Manager{
		fs:         fs,
		pluginsDir: pluginsDirIn(filepath.Join(configDir, "dms")),
		lockPath:   filepath.Join(configDir, "dms", "plugins.lock.json"),
		systemDir:  systemPluginsDir,
		gitClient:  gitClient,
	}
	for i := range Apps {
		app := &Apps[i]
		m.apps = append(m.apps, &Manager{
			fs:         fs,
			pluginsDir: pluginsDirIn(filepath.Join(configDir, app.ConfigDir)),
			lockPath:   filepath.Join(configDir, app.ConfigDir, "plugins.lock.json"),
			systemDir:  app.SystemDir,
			gitClient:  gitClient,
			app:        app,
		})
	}
	return m, nil
}

func pluginsDirIn(appDir string) string {
	path := filepath.Join(appDir, "plugins")
	if resolved, err := filepath.EvalSymlinks(path); err == nil {
		return resolved
	}
	if resolved, err := filepath.EvalSymlinks(appDir); err == nil {
		return filepath.Join(resolved, "plugins")
	}
	return path
}

func (m *Manager) scope(plugin Plugin) *Manager {
	for _, scoped := range m.apps {
		if slices.Contains(plugin.Capabilities, scoped.app.ID) {
			return scoped
		}
	}
	return m
}

func (m *Manager) scopes() []*Manager {
	return append([]*Manager{m}, m.apps...)
}

// entries lists what is in the plugin folders, read from disk so nothing is matched by path.
func (m *Manager) entries() []installed {
	var found []installed
	for _, dir := range []string{m.pluginsDir, m.systemPluginsDir()} {
		if dir == "" {
			continue
		}
		items, err := afero.ReadDir(m.fs, dir)
		if err != nil {
			continue
		}
		for _, item := range items {
			name := item.Name()
			if name == ".repos" || strings.HasSuffix(name, ".meta") {
				continue
			}
			path := filepath.Join(dir, name)
			if info, err := m.fs.Stat(path); err != nil || !info.IsDir() {
				continue
			}
			entry := installed{scope: m, path: path}
			if manifest := m.getPluginManifest(path); manifest != nil {
				entry.id, entry.name = manifest.ID, manifest.Name
			}
			found = append(found, entry)
		}
	}
	return found
}

// withID keeps one entry per folder set, the user's copy before a system one, as the shell loads it.
func withID(all []installed, id string) []installed {
	var found []installed
	for _, entry := range all {
		if entry.id != id {
			continue
		}
		i := slices.IndexFunc(found, func(f installed) bool { return f.scope == entry.scope })
		switch {
		case i < 0:
			found = append(found, entry)
		case entry.path == filepath.Join(entry.scope.pluginsDir, id):
			found[i] = entry
		}
	}
	return found
}

// resolve finds the one installed plugin idOrName means, so a write never lands on a namesake.
// A manifest id beats a name, the registry only adds a name the manifest lacks, and a folder name
// only counts for a shell folder with no manifest.
func (m *Manager) resolve(idOrName string, listed []Plugin) (installed, error) {
	if idOrName == "" {
		return installed{}, fmt.Errorf("plugin not found: %s", idOrName)
	}
	var all []installed
	for _, scoped := range m.scopes() {
		for _, entry := range scoped.entries() {
			if !slices.ContainsFunc(all, func(i installed) bool { return i.path == entry.path }) {
				all = append(all, entry)
			}
		}
	}
	found := withID(all, idOrName)
	// A copy of the same id that dms cannot write to does not make the one it can ambiguous.
	if len(found) > 1 {
		writable := slices.DeleteFunc(slices.Clone(found), func(i installed) bool {
			return i.scope.isSystemPlugin(i.path) || i.scope.skipsUnmanaged(i.path)
		})
		if len(writable) == 1 {
			found = writable
		}
	}
	if len(found) == 0 {
		for _, entry := range all {
			if entry.name == idOrName {
				found = append(found, entry)
			}
		}
		for _, plugin := range listed {
			if plugin.Name != idOrName {
				continue
			}
			for _, entry := range withID(all, plugin.ID) {
				if entry.scope == m.scope(plugin) && !slices.Contains(found, entry) {
					found = append(found, entry)
				}
			}
		}
	}
	if len(found) == 0 && utils.IsSafePathComponent(idOrName) {
		folder := filepath.Join(m.pluginsDir, idOrName)
		for _, entry := range all {
			if entry.scope == m && entry.id == "" && entry.path == folder {
				found = append(found, entry)
			}
		}
	}
	switch len(found) {
	case 0:
		return installed{}, fmt.Errorf("plugin not found: %s", idOrName)
	case 1:
		return found[0], nil
	}
	return installed{}, fmt.Errorf("%q matches more than one installed plugin", idOrName)
}

// listedFor is the registry entry of an installed plugin, never one listed for another app.
func (m *Manager) listedFor(found installed, listed []Plugin) *Plugin {
	for i := range listed {
		if listed[i].ID == found.key() && m.scope(listed[i]) == found.scope {
			return &listed[i]
		}
	}
	return nil
}

func (m *Manager) systemPluginsDir() string {
	if m.systemDir == "" && m.app == nil {
		return systemPluginsDir
	}
	return m.systemDir
}

func (m *Manager) isSystemPlugin(path string) bool {
	dir := m.systemPluginsDir()
	return dir != "" && strings.HasPrefix(path, dir+string(filepath.Separator))
}

// isManaged reports whether the app's lock records the plugin, so one placed there by hand is left alone.
func (m *Manager) isManaged(pluginPath string) bool {
	id := filepath.Base(pluginPath)
	if filepath.Dir(pluginPath) != m.pluginsDir || m.getPluginID(pluginPath) != id {
		return false
	}
	lock, err := m.ensureLockfile()
	if err != nil {
		return false
	}
	_, ok := lock.Plugins[id]
	return ok
}

func (m *Manager) skipsUnmanaged(pluginPath string) bool {
	return m.app != nil && !m.isManaged(pluginPath)
}

func (m *Manager) IsInstalled(plugin Plugin) (bool, error) {
	return m.scope(plugin).isInstalled(plugin)
}

func (m *Manager) isInstalled(plugin Plugin) (bool, error) {
	path, err := m.findInstalledPath(plugin.ID)
	if err != nil {
		return false, err
	}
	return path != "", nil
}

func (m *Manager) findInstalledPath(pluginID string) (string, error) {
	// Check user plugins directory
	path, err := m.findInDir(m.pluginsDir, pluginID)
	if err != nil {
		return "", err
	}
	if path != "" {
		return path, nil
	}

	return m.findInDir(m.systemPluginsDir(), pluginID)
}

func (m *Manager) findInDir(dir, pluginID string) (string, error) {
	if !utils.IsSafePathComponent(pluginID) {
		return "", fmt.Errorf("invalid plugin id: %q", pluginID)
	}
	if dir == "" {
		return "", nil
	}

	// First, check if folder with exact ID name exists
	exactPath := filepath.Join(dir, pluginID)
	if exists, _ := afero.DirExists(m.fs, exactPath); exists {
		return exactPath, nil
	}

	// Scan all folders and check plugin.json for matching ID
	exists, err := afero.DirExists(m.fs, dir)
	if err != nil || !exists {
		return "", nil
	}

	entries, err := afero.ReadDir(m.fs, dir)
	if err != nil {
		return "", nil
	}

	for _, entry := range entries {
		name := entry.Name()
		if name == ".repos" || strings.HasSuffix(name, ".meta") {
			continue
		}

		fullPath := filepath.Join(dir, name)
		isPlugin := entry.IsDir() || entry.Mode()&os.ModeSymlink != 0
		if !isPlugin {
			if info, err := m.fs.Stat(fullPath); err == nil && info.IsDir() {
				isPlugin = true
			}
		}

		if isPlugin && m.getPluginID(fullPath) == pluginID {
			return fullPath, nil
		}
	}

	return "", nil
}

func (m *Manager) Install(plugin Plugin) error {
	return m.scope(plugin).install(plugin)
}

func (m *Manager) install(plugin Plugin) error {
	// .repos and *.meta are what the plugin folder itself uses.
	if !utils.IsSafePathComponent(plugin.ID) || plugin.ID == ".repos" || strings.HasSuffix(plugin.ID, ".meta") {
		return fmt.Errorf("invalid plugin id: %q", plugin.ID)
	}

	pluginPath := filepath.Join(m.pluginsDir, plugin.ID)
	repoPath := pluginPath

	exists, err := m.lexists(pluginPath)
	if err != nil {
		return fmt.Errorf("failed to check if plugin exists: %w", err)
	}

	if exists {
		return fmt.Errorf("plugin already installed: %s", plugin.Name)
	}
	if strings.TrimSpace(plugin.Repo) == "" {
		return fmt.Errorf("plugin repository is required")
	}
	if err := validatePluginRepo(plugin.Repo); err != nil {
		return err
	}
	if err := validatePluginRepoPath(plugin.Path); err != nil {
		return err
	}
	if _, err := m.ensureLockfile(); err != nil {
		return err
	}

	if err := m.fs.MkdirAll(m.pluginsDir, 0o755); err != nil {
		return fmt.Errorf("failed to create plugins directory: %w", err)
	}

	reposDir := filepath.Join(m.pluginsDir, ".repos")
	if err := m.fs.MkdirAll(reposDir, 0o755); err != nil {
		return fmt.Errorf("failed to create repos directory: %w", err)
	}

	if plugin.Path != "" {
		repoName := m.getRepoName(plugin.Repo)
		repoPath = filepath.Join(reposDir, repoName)

		idsKept := m.idsKept(repoPath)
		err := m.refreshRepository(repoPath, plugin.Repo, func(dir, revision string) error {
			if err := idsKept(dir, revision); err != nil {
				return err
			}
			return m.idIsFree(dir, revision, plugin.Path)
		})
		if err != nil {
			return err
		}

		sourcePath := filepath.Join(repoPath, plugin.Path)
		sourceExists, err := afero.DirExists(m.fs, sourcePath)
		if err != nil {
			return fmt.Errorf("failed to check plugin path: %w", err)
		}
		if !sourceExists {
			return fmt.Errorf("plugin path does not exist in repository: %s", plugin.Path)
		}

		if err := m.createSymlink(sourcePath, pluginPath); err != nil {
			return fmt.Errorf("failed to create symlink: %w", err)
		}
		// An app's lock already says where a plugin came from, so only the shell keeps the sidecar.
		if m.app == nil {
			metaContent := fmt.Sprintf("repo=%s\npath=%s\nrepodir=%s", plugin.Repo, plugin.Path, repoName)
			if err := afero.WriteFile(m.fs, pluginPath+".meta", []byte(metaContent), 0o644); err != nil {
				m.fs.Remove(pluginPath) //nolint:errcheck
				return fmt.Errorf("failed to write plugin repository metadata: %w", err)
			}
		}

	} else {
		err := m.cloneRepository(pluginPath, plugin.Repo, func(dir, revision string) error {
			return m.idIsFree(dir, revision, "")
		})
		if err != nil {
			return err
		}
	}

	remove := func() {
		if plugin.Path == "" {
			m.fs.RemoveAll(pluginPath) //nolint:errcheck
			return
		}
		m.fs.Remove(pluginPath) //nolint:errcheck
		if m.app == nil {
			m.fs.Remove(pluginPath + ".meta") //nolint:errcheck
		}
	}
	err = m.checkManifestID(plugin.ID, pluginPath)
	if err == nil {
		if err = m.recordInstalledPlugin(plugin, repoPath); err != nil {
			err = fmt.Errorf("failed to update plugin lockfile: %w", err)
		}
	}
	if err != nil {
		remove()
	}
	return err
}

// An app plugin is only managed under its manifest id, so one that carries another id would
// install and then never be touched again.
func (m *Manager) checkManifestID(id, pluginPath string) error {
	if m.app == nil {
		return nil
	}
	if actual := m.getPluginID(pluginPath); actual != id {
		return fmt.Errorf("plugin %q has manifest id %q", id, actual)
	}
	return nil
}

// lexists also sees a file or a dangling link, which a failed clone would otherwise clear away.
func (m *Manager) lexists(path string) (bool, error) {
	lstater, ok := m.fs.(afero.Lstater)
	if !ok {
		return afero.Exists(m.fs, path)
	}
	_, _, err := lstater.LstatIfPossible(path)
	if os.IsNotExist(err) {
		return false, nil
	}
	return err == nil, err
}

func (m *Manager) getRepoName(repoURL string) string {
	hash := sha256.Sum256([]byte(repoURL))
	return hex.EncodeToString(hash[:])[:16]
}

func (m *Manager) createSymlink(source, dest string) error {
	if symlinkFs, ok := m.fs.(afero.Symlinker); ok {
		return symlinkFs.SymlinkIfPossible(source, dest)
	}
	return os.Symlink(source, dest)
}

func (m *Manager) updateAt(plugin Plugin, pluginPath string) error {
	if m.isSystemPlugin(pluginPath) {
		return fmt.Errorf("cannot update system plugin: %s", plugin.Name)
	}
	if m.skipsUnmanaged(pluginPath) {
		return fmt.Errorf("%w: %s", ErrNotManaged, plugin.Name)
	}

	lock, err := m.ensureLockfile()
	if err != nil {
		return err
	}
	if locked, ok := lock.Plugins[plugin.ID]; ok {
		plugin.Repo = locked.Repo
		plugin.Path = locked.Path
	}
	if plugin.Repo == "" {
		plugin.Repo, err = m.gitClient.OriginURL(pluginPath)
		if err != nil {
			return fmt.Errorf("failed to read plugin origin: %w", err)
		}
	}

	repoPath := pluginPath
	if plugin.Path != "" {
		repoPath = m.repositoryPath(plugin.ID, LockedPlugin{Repo: plugin.Repo, Path: plugin.Path})
	}
	if err := m.refreshRepository(repoPath, plugin.Repo, m.idsKept(repoPath)); err != nil {
		return err
	}

	if err := m.recordInstalledPlugin(plugin, repoPath); err != nil {
		if locked, ok := lock.Plugins[plugin.ID]; ok {
			m.gitClient.CheckoutRevision(repoPath, locked.Commit) //nolint:errcheck
		}
		return err
	}
	return nil
}

func (m *Manager) uninstallAt(plugin Plugin, pluginPath string) error {
	if m.isSystemPlugin(pluginPath) {
		return fmt.Errorf("cannot uninstall system plugin: %s", plugin.Name)
	}
	if m.skipsUnmanaged(pluginPath) {
		return fmt.Errorf("%w: %s", ErrNotManaged, plugin.Name)
	}

	lock, err := m.ensureLockfile()
	if err != nil {
		return err
	}
	if locked, ok := lock.Plugins[plugin.ID]; ok {
		plugin.Repo = locked.Repo
		plugin.Path = locked.Path
	}
	updatedLock := lock.Clone()
	delete(updatedLock.Plugins, plugin.ID)
	if err := m.lockStore().Write(updatedLock); err != nil {
		return err
	}
	rollbackLock := func(err error) error {
		if rollbackErr := m.lockStore().Write(lock); rollbackErr != nil {
			return fmt.Errorf("%w (also failed to restore plugin lockfile: %v)", err, rollbackErr)
		}
		return err
	}

	metaPath := pluginPath + ".meta"
	if plugin.Path != "" {
		reposDir := filepath.Join(m.pluginsDir, ".repos")
		repoName := m.getRepoName(plugin.Repo)
		repoPath := filepath.Join(reposDir, repoName)

		shouldCleanup, err := m.shouldCleanupRepo(plugin.Repo, plugin.ID)
		if err != nil {
			return rollbackLock(fmt.Errorf("failed to check repo cleanup: %w", err))
		}

		if err := m.fs.Remove(pluginPath); err != nil {
			return rollbackLock(fmt.Errorf("failed to remove symlink: %w", err))
		}

		if metaExists, _ := afero.Exists(m.fs, metaPath); metaExists && m.app == nil {
			if err := m.fs.Remove(metaPath); err != nil {
				return rollbackLock(fmt.Errorf("failed to remove metadata: %w", err))
			}
		}

		if shouldCleanup {
			if err := m.fs.RemoveAll(repoPath); err != nil {
				return rollbackLock(fmt.Errorf("failed to cleanup repository: %w", err))
			}
		}
	} else {
		if err := m.fs.RemoveAll(pluginPath); err != nil {
			return rollbackLock(fmt.Errorf("failed to remove plugin: %w", err))
		}
	}

	return nil
}

func (m *Manager) shouldCleanupRepo(repoURL, excludePlugin string) (bool, error) {
	lock, err := m.ensureLockfile()
	if err != nil {
		return false, err
	}
	for id, plugin := range lock.Plugins {
		if id == excludePlugin {
			continue
		}
		if plugin.Repo == repoURL && plugin.Path != "" {
			return false, nil
		}
	}

	return true, nil
}

func (m *Manager) ListInstalled() ([]string, error) {
	installed, err := m.listInstalled()
	if err != nil {
		return nil, err
	}
	for _, scoped := range m.apps {
		ids, err := scoped.listInstalled()
		if err != nil {
			log.Warn("failed to list app plugins", "app", scoped.app.Name, "err", err)
		}
		installed = append(installed, ids...)
	}
	slices.Sort(installed)
	return slices.Compact(installed), nil
}

func (m *Manager) listInstalled() ([]string, error) {
	installedMap := make(map[string]bool)

	exists, err := afero.DirExists(m.fs, m.pluginsDir)
	if err != nil {
		return nil, err
	}

	if exists {
		entries, err := afero.ReadDir(m.fs, m.pluginsDir)
		if err != nil {
			return nil, fmt.Errorf("failed to read plugins directory: %w", err)
		}

		for _, entry := range entries {
			name := entry.Name()
			if name == ".repos" || strings.HasSuffix(name, ".meta") {
				continue
			}

			fullPath := filepath.Join(m.pluginsDir, name)
			isPlugin := false

			if entry.IsDir() {
				isPlugin = true
			} else if entry.Mode()&os.ModeSymlink != 0 {
				isPlugin = true
			} else {
				info, err := m.fs.Stat(fullPath)
				if err == nil && info.IsDir() {
					isPlugin = true
				}
			}

			if isPlugin {
				// Read plugin.json to get the actual plugin ID
				pluginID := m.getPluginID(fullPath)
				if pluginID != "" {
					installedMap[pluginID] = true
				}
			}
		}
	}

	systemPluginsDir := m.systemPluginsDir()
	systemExists, err := afero.DirExists(m.fs, systemPluginsDir)
	if err == nil && systemExists {
		entries, err := afero.ReadDir(m.fs, systemPluginsDir)
		if err == nil {
			for _, entry := range entries {
				if entry.IsDir() {
					fullPath := filepath.Join(systemPluginsDir, entry.Name())
					// Read plugin.json to get the actual plugin ID
					pluginID := m.getPluginID(fullPath)
					if pluginID != "" {
						installedMap[pluginID] = true
					}
				}
			}
		}
	}

	var installed []string
	for name := range installedMap {
		installed = append(installed, name)
	}

	return installed, nil
}

// getPluginID reads the plugin.json file and returns the plugin ID
func (m *Manager) getPluginID(pluginPath string) string {
	data, err := afero.ReadFile(m.fs, filepath.Join(pluginPath, "plugin.json"))
	if err != nil {
		return ""
	}
	return manifestID(data)
}

// manifestID is read apart from the other fields: the shell takes a plugin whatever they hold.
func manifestID(data []byte) string {
	var id string
	if err := utils.UnmarshalExact(data, map[string]any{"id": &id}); err != nil {
		return ""
	}
	return id
}

func (m *Manager) getPluginManifest(pluginPath string) *pluginManifest {
	manifestPath := filepath.Join(pluginPath, "plugin.json")
	data, err := afero.ReadFile(m.fs, manifestPath)
	if err != nil {
		return nil
	}

	var manifest pluginManifest
	if err := json.Unmarshal(data, &manifest); err != nil {
		return nil
	}

	return &manifest
}

type pluginManifest struct {
	ID      string
	Name    string
	Grants  json.RawMessage
	Lyrics  *LyricsProvider
	Weather *WeatherProvider
}

func (m *pluginManifest) UnmarshalJSON(data []byte) error {
	return utils.UnmarshalExact(data, map[string]any{
		"id":      &m.ID,
		"name":    &m.Name,
		"grants":  &m.Grants,
		"lyrics":  &m.Lyrics,
		"weather": &m.Weather,
	})
}

// providerCommand is the program a manifest names for the daemon to run, inside the
// plugin's own directory. A path that leads out of it names something else's program.
func providerCommand(pluginDir, command string) (string, bool) {
	joined := filepath.Join(pluginDir, command)
	rel, err := filepath.Rel(pluginDir, joined)
	if err != nil || rel == "." || rel == ".." || strings.HasPrefix(rel, ".."+string(filepath.Separator)) || filepath.IsAbs(command) {
		return "", false
	}
	return joined, true
}

// confined plugins list what they may reach, and the shell holds them to it. A provider
// command would run outside of that, so their manifests cannot name one.
func (m *pluginManifest) confined() bool {
	return len(m.Grants) > 0 && string(m.Grants) != "null"
}

func (m *Manager) GetPluginsDir() string {
	return m.pluginsDir
}

func (m *Manager) UninstallByIDOrName(idOrName string, listed []Plugin) error {
	found, err := m.resolve(idOrName, listed)
	if err != nil {
		return err
	}
	return found.scope.uninstallFound(found.path, idOrName, m.listedFor(found, listed))
}

func (m *Manager) uninstallByID(id string) error {
	pluginPath, err := m.findInstalledPath(id)
	if err != nil {
		return err
	}
	if pluginPath == "" {
		return fmt.Errorf("plugin not found: %s", id)
	}
	return m.uninstallFound(pluginPath, id, nil)
}

func (m *Manager) uninstallFound(pluginPath, idOrName string, listed *Plugin) error {
	if m.isSystemPlugin(pluginPath) {
		return fmt.Errorf("cannot uninstall system plugin: %s", idOrName)
	}
	if m.skipsUnmanaged(pluginPath) {
		return fmt.Errorf("%w: %s", ErrNotManaged, idOrName)
	}
	manifest := m.getPluginManifest(pluginPath)
	if manifest != nil {
		lock, err := m.ensureLockfile()
		if err != nil {
			return err
		}
		if locked, ok := lock.Plugins[manifest.ID]; ok {
			return m.uninstallAt(Plugin{ID: manifest.ID, Name: manifest.Name, Repo: locked.Repo, Path: locked.Path}, pluginPath)
		}
	}
	if listed != nil {
		return m.uninstallAt(*listed, pluginPath)
	}

	metaPath := pluginPath + ".meta"
	metaExists, _ := afero.Exists(m.fs, metaPath)

	if metaExists {
		if err := m.fs.Remove(pluginPath); err != nil {
			return fmt.Errorf("failed to remove symlink: %w", err)
		}
		if err := m.fs.Remove(metaPath); err != nil {
			return fmt.Errorf("failed to remove metadata: %w", err)
		}
	} else {
		if err := m.fs.RemoveAll(pluginPath); err != nil {
			return fmt.Errorf("failed to remove plugin: %w", err)
		}
	}

	return nil
}

func (m *Manager) UpdateByIDOrName(idOrName string, listed []Plugin) error {
	found, err := m.resolve(idOrName, listed)
	if err != nil {
		return err
	}
	return found.scope.updateFound(found.path, idOrName, m.listedFor(found, listed))
}

func (m *Manager) updateFound(pluginPath, idOrName string, listed *Plugin) error {
	if m.isSystemPlugin(pluginPath) {
		return fmt.Errorf("cannot update system plugin: %s", idOrName)
	}
	if m.skipsUnmanaged(pluginPath) {
		return fmt.Errorf("%w: %s", ErrNotManaged, idOrName)
	}
	manifest := m.getPluginManifest(pluginPath)
	if manifest != nil {
		lock, err := m.ensureLockfile()
		if err != nil {
			return err
		}
		if locked, ok := lock.Plugins[manifest.ID]; ok {
			return m.updateAt(Plugin{ID: manifest.ID, Name: manifest.Name, Repo: locked.Repo, Path: locked.Path}, pluginPath)
		}
	}
	if listed != nil {
		return m.updateAt(*listed, pluginPath)
	}

	metaPath := pluginPath + ".meta"
	metaExists, _ := afero.Exists(m.fs, metaPath)

	if metaExists {
		// Plugin is from monorepo, but we don't know the repo URL without registry
		// Just try to pull from existing .git in the symlink target
		return fmt.Errorf("cannot update monorepo plugin without registry info: %s", idOrName)
	}

	revision, err := m.gitClient.Fetch(pluginPath)
	if err != nil {
		return fmt.Errorf("failed to update plugin: %w", err)
	}
	if err := m.idsKept(pluginPath)(pluginPath, revision); err != nil {
		return err
	}
	if err := m.gitClient.FastForward(pluginPath, revision); err != nil {
		return fmt.Errorf("failed to update plugin: %w", err)
	}
	if manifest == nil {
		return nil
	}
	repo, err := m.gitClient.OriginURL(pluginPath)
	if err != nil {
		return fmt.Errorf("failed to read plugin origin: %w", err)
	}
	return m.recordInstalledPlugin(Plugin{ID: manifest.ID, Name: manifest.Name, Repo: repo}, pluginPath)
}

func (m *Manager) HasUpdates(idOrName string, listed []Plugin) (hasUpdates bool, diffURL string, err error) {
	found, err := m.resolve(idOrName, listed)
	if err != nil {
		return false, "", err
	}
	plugin := Plugin{ID: found.key()}
	if entry := m.listedFor(found, listed); entry != nil {
		plugin = *entry
	}
	return found.scope.hasUpdates(found.path, found.key(), plugin)
}

func (m *Manager) hasUpdates(pluginPath, pluginID string, plugin Plugin) (hasUpdates bool, diffURL string, err error) {
	if m.isSystemPlugin(pluginPath) || m.skipsUnmanaged(pluginPath) {
		return false, "", nil
	}

	// Loaded after the checks above so looking at a system plugin never creates a lockfile.
	lock, err := m.ensureLockfile()
	if err != nil {
		return false, "", err
	}
	if locked, ok := lock.Plugins[pluginID]; ok {
		plugin.Repo = locked.Repo
		plugin.Path = locked.Path
	}

	repoPath := pluginPath
	if plugin.Path != "" {
		repoPath = m.repositoryPath(pluginID, LockedPlugin{Repo: plugin.Repo, Path: plugin.Path})
	}
	if resolved, err := filepath.EvalSymlinks(repoPath); err == nil {
		repoPath = resolved
	}
	hasUp, localHash, remoteHash, err := m.gitClient.HasUpdates(repoPath)

	if err != nil {
		return false, "", err
	}

	diffURL = plugin.Repo
	if diffURL != "" {
		diffURL = strings.TrimSuffix(diffURL, ".git")
		if hasUp && len(localHash) >= 7 && len(remoteHash) >= 7 {
			diffURL = fmt.Sprintf("%s/compare/%s...%s", diffURL, localHash[:7], remoteHash[:7])
		}
	}
	return hasUp, diffURL, nil
}
