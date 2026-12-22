package distros

import (
	"context"
	"fmt"
	"os"
	"os/exec"
	"strings"

	"github.com/duxlabs-dev/dux-shell/core/internal/deps"
	"github.com/duxlabs-dev/dux-shell/core/internal/lazyregexp"
	"github.com/duxlabs-dev/dux-shell/core/internal/privesc"
)

// AerynOS ships the Dux stack in its own moss repo, so nothing third party is added.
const aerynSystemModel = "/etc/moss/system-model.kdl"

func init() {
	Register("aerynos", "#A4B465", FamilyAerynOS, func(config DistroConfig, logChan chan<- string) Distribution {
		return NewAerynOSDistribution(config, logChan)
	})
}

type AerynOSDistribution struct {
	*BaseDistribution
	config DistroConfig
}

func NewAerynOSDistribution(config DistroConfig, logChan chan<- string) *AerynOSDistribution {
	return &AerynOSDistribution{
		BaseDistribution: NewBaseDistribution(logChan),
		config:           config,
	}
}

func (a *AerynOSDistribution) GetID() string {
	return a.config.ID
}

func (a *AerynOSDistribution) GetColorHex() string {
	return a.config.ColorHex
}

func (a *AerynOSDistribution) GetFamily() DistroFamily {
	return a.config.Family
}

func (a *AerynOSDistribution) GetPackageManager() PackageManagerType {
	return PackageManagerMoss
}

func (a *AerynOSDistribution) DetectDependencies(ctx context.Context, wm deps.WindowManager) ([]deps.Dependency, error) {
	return a.DetectDependenciesWithTerminal(ctx, wm, deps.TerminalGhostty)
}

// No dux-greeter package exists in the AerynOS repo, so the greeter is not offered.
func (a *AerynOSDistribution) DetectDependenciesWithTerminal(ctx context.Context, wm deps.WindowManager, terminal deps.Terminal) ([]deps.Dependency, error) {
	installed := mossPackages(ctx, "--installed")
	has := func(pkg string) bool { _, ok := installed[pkg]; return ok }

	compositor := a.detectWindowManager(wm)
	compositor.CanToggle = false

	dependencies := []deps.Dependency{
		a.detectDMS(installed),
		a.detectSpecificTerminal(terminal),
		a.detectGit(),
		compositor,
		a.detectDuxQtRuntime(),
		a.detectPackage("xdg-desktop-portal-gtk", "Desktop integration portal for GTK", has("xdg-desktop-portal-gtk")),
		a.detectPackage("accountsservice", "D-Bus interface for user account query and manipulation", has("accountsservice")),
	}

	if wm == deps.WindowManagerHyprland {
		dependencies = append(dependencies, a.detectHyprlandTools()...)
		dependencies = append(dependencies, a.detectHyprlandGuiutils())
	}
	if wm == deps.WindowManagerNiri || wm == deps.WindowManagerMango {
		dependencies = append(dependencies, a.detectPackage("xwayland-satellite", "Xwayland support", has("xwayland-satellite")))
	}

	return append(dependencies,
		a.detectMatugen(),
		a.detectDanksearch(),
		a.detectDankCalendar(),
		a.detectDuxFiles(),
	), nil
}

// dankmaterialshell is the transitional name from before the rename.
func (a *AerynOSDistribution) detectDMS(installed map[string]string) deps.Dependency {
	dep := deps.Dependency{
		Name:        "dms (Dux Shell)",
		Status:      deps.StatusMissing,
		Description: "Desktop Management System package",
		Required:    true,
		Variant:     deps.VariantStable,
	}
	for _, pkg := range []string{"dux-shell", "dankmaterialshell"} {
		if version, ok := installed[pkg]; ok {
			dep.Status = deps.StatusInstalled
			dep.Version = version
			return dep
		}
	}
	if a.commandExists("dms") {
		dep.Status = deps.StatusInstalled
	}
	return dep
}

var ansiEscape = lazyregexp.New(`\x1b\[[0-9;]*m`)

// mossPackages maps each package moss lists to its version. moss exits non-zero on an empty list.
func mossPackages(ctx context.Context, filter string) map[string]string {
	cmd := exec.CommandContext(ctx, "moss", "pkg", "list", filter)
	cmd.Env = append(os.Environ(), "NO_COLOR=1")
	out, err := cmd.Output()
	if err != nil {
		return map[string]string{}
	}
	return parseMossList(string(out))
}

// Lines read "<name>   <version>-<release> - <summary>".
func parseMossList(out string) map[string]string {
	installed := make(map[string]string)
	for line := range strings.Lines(ansiEscape().ReplaceAllString(out, "")) {
		fields := strings.Fields(line)
		if len(fields) < 2 {
			continue
		}
		installed[fields[0]] = fields[1]
	}
	return installed
}

func (a *AerynOSDistribution) GetPackageMapping(wm deps.WindowManager) map[string]PackageMapping {
	return a.GetPackageMappingWithVariants(wm, nil)
}

func (a *AerynOSDistribution) GetPackageMappingWithVariants(wm deps.WindowManager, _ map[string]deps.PackageVariant) map[string]PackageMapping {
	system := func(name string) PackageMapping {
		return PackageMapping{Name: name, Repository: RepoTypeSystem}
	}
	packages := map[string]PackageMapping{
		"git":                    system("git"),
		"ghostty":                system("ghostty"),
		"kitty":                  system("kitty"),
		"alacritty":              system("alacritty"),
		"xdg-desktop-portal-gtk": system("xdg-desktop-portal-gtk"),
		"accountsservice":        system("accountsservice"),
		"dms (Dux Shell)":        system("dux-shell"),
		"dux-qt-runtime":         system("dux-qt-runtime"),
		"matugen":                system("matugen"),
		"dux-search":             system("dux-search"),
		"dux-calendar":           system("dux-calendar"),
		"dux-files":              system("dux-files"),
	}

	switch wm {
	case deps.WindowManagerHyprland:
		packages["hyprland"] = system("hyprland")
		packages["hyprctl"] = system("hyprland")
		packages["jq"] = system("jq")
		packages["hyprland-guiutils"] = system("hyprland-guiutils")
	case deps.WindowManagerNiri:
		packages["niri"] = system("niri")
		packages["xwayland-satellite"] = system("xwayland-satellite")
	case deps.WindowManagerMango:
		packages["mango"] = system("mangowm")
		packages["xwayland-satellite"] = system("xwayland-satellite")
	}

	return packages
}

func (a *AerynOSDistribution) InstallPrerequisites(ctx context.Context, sudoPassword string, progressChan chan<- InstallProgressMsg) error {
	progressChan <- InstallProgressMsg{
		Phase:     PhasePrerequisites,
		Progress:  0.06,
		Step:      "Checking moss...",
		LogOutput: "Checking for moss",
	}
	if _, err := exec.LookPath("moss"); err != nil {
		return fmt.Errorf("moss not found; the AerynOS package manager is required: %w", err)
	}
	return nil
}

func (a *AerynOSDistribution) InstallPackages(ctx context.Context, dependencies []deps.Dependency, wm deps.WindowManager, sudoPassword string, reinstallFlags map[string]bool, disabledFlags map[string]bool, skipGlobalUseFlags bool, progressChan chan<- InstallProgressMsg) error {
	if err := a.InstallPrerequisites(ctx, sudoPassword, progressChan); err != nil {
		return fmt.Errorf("failed to install prerequisites: %w", err)
	}

	if _, err := os.Stat(aerynSystemModel); err == nil {
		a.log(fmt.Sprintf("Warning: %s is present, so moss runs in model mode: packages added now are removed by the next 'moss sync' unless you add them to that file", aerynSystemModel))
	}

	pkgs := aerynPackageNames(a.GetPackageMapping(wm), dependencies, reinstallFlags, disabledFlags)
	if len(pkgs) > 0 {
		if err := a.runMoss(ctx, sudoPassword, progressChan, "Refreshing moss repositories...", "moss repo update", 0.20, 0.35); err != nil {
			return err
		}
		var skipped []string
		pkgs, skipped = withoutUnpublished(pkgs, mossPackages(ctx, "--available"))
		for _, pkg := range skipped {
			a.log(fmt.Sprintf("%s is not in the enabled moss repositories yet; skipping it, dux-shell still brings its own runtime", pkg))
		}
		if len(pkgs) > 0 {
			if err := a.runMoss(ctx, sudoPassword, progressChan, fmt.Sprintf("Installing %d moss packages...", len(pkgs)), mossAddCommand(pkgs), 0.40, 0.85); err != nil {
				return err
			}
		}
	}

	progressChan <- InstallProgressMsg{
		Phase:      PhaseComplete,
		Progress:   1.0,
		Step:       "Installation complete!",
		IsComplete: true,
		LogOutput:  "All packages installed and configured successfully",
	}
	return nil
}

func (a *AerynOSDistribution) runMoss(ctx context.Context, sudoPassword string, progressChan chan<- InstallProgressMsg, step, command string, start, end float64) error {
	progressChan <- InstallProgressMsg{
		Phase:       PhaseSystemPackages,
		Progress:    start,
		Step:        step,
		NeedsSudo:   true,
		CommandInfo: "sudo " + command,
	}
	if err := a.runWithProgress(privesc.ExecCommand(ctx, sudoPassword, command), progressChan, PhaseSystemPackages, start, end); err != nil {
		return fmt.Errorf("failed to run %s: %w", command, err)
	}
	return nil
}

// dux-qt-runtime reaches the default unstable stream later than volatile, and moss fails the whole add on one
// unknown name. dux-shell depends on the runtime it needs, so skipping it here is safe.
func withoutUnpublished(pkgs []string, available map[string]string) (keep, skipped []string) {
	for _, pkg := range pkgs {
		if _, ok := available[pkg]; pkg == "dux-qt-runtime" && !ok {
			skipped = append(skipped, pkg)
			continue
		}
		keep = append(keep, pkg)
	}
	return keep, skipped
}

// moss install and moss remove only print help; pkg add is the real command.
func mossAddCommand(pkgs []string) string {
	return "moss -y pkg add " + strings.Join(pkgs, " ")
}

func aerynPackageNames(mapping map[string]PackageMapping, dependencies []deps.Dependency, reinstallFlags, disabledFlags map[string]bool) []string {
	seen := make(map[string]bool)
	var pkgs []string
	for _, dep := range dependencies {
		if disabledFlags[dep.Name] || (dep.Status == deps.StatusInstalled && !reinstallFlags[dep.Name]) {
			continue
		}
		pkg, ok := mapping[dep.Name]
		if !ok || seen[pkg.Name] {
			continue
		}
		seen[pkg.Name] = true
		pkgs = append(pkgs, pkg.Name)
	}
	return pkgs
}
