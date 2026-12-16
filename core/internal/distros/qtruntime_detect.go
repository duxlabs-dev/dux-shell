package distros

import (
	"context"
	"time"

	"github.com/duxlabs-dev/dux-go/qtruntime"
	"github.com/duxlabs-dev/dux-shell/core/internal/deps"
)

var probeDuxQtRuntime = func(ctx context.Context) error {
	return qtruntime.Command(ctx, "--version").Run()
}

func (b *BaseDistribution) detectDuxQtRuntime() deps.Dependency {
	dep := deps.Dependency{
		Name:        "dux-qt-runtime",
		Description: "Quickshell runtime: dux-qt-runtime embedded in dms or installed as a package",
		Required:    true,
		Variant:     deps.VariantStable,
		Status:      deps.StatusMissing,
	}
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	if err := probeDuxQtRuntime(ctx); err == nil {
		dep.Status = deps.StatusInstalled
	}
	return dep
}
