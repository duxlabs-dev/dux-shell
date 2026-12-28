package dgop

import (
	"context"
	"errors"
	"fmt"
	"slices"
	"time"

	"github.com/duxlabs-dev/dux-go/ipc"
	"github.com/duxlabs-dev/dux-go/ipc/params"
	"github.com/duxlabs-dev/dux-gop/gops"
	"github.com/duxlabs-dev/dux-gop/models"
)

const metaTimeout = 10 * time.Second

var util = gops.NewGopsUtil()

func Close() { util.Close() }

func HandleRequest(conn *ipc.ConnWriter, req ipc.Request) {
	result, err := Call(req.Method, req.Params)
	if err != nil {
		conn.RespondError(req.ID, err.Error())
		return
	}
	conn.Respond(req.ID, result)
}

// Call answers one dgop.* request on the low-priority worker. The socket handler and the privileged sysmon
// helper both go through it.
func Call(method string, p map[string]any) (result any, err error) {
	runLowPriority(func() { result, err = call(method, p) })
	return result, err
}

func call(method string, p map[string]any) (any, error) {
	switch method {
	case "dgop.meta":
		modules := params.StringSlice(p, "modules")
		if len(modules) == 0 {
			return nil, errors.New("modules is required")
		}
		ctx, cancel := context.WithTimeout(context.Background(), metaTimeout)
		defer cancel()
		return meta(ctx, modules, metaParamsFrom(p), params.StringSlice(p, "usageOnly"))
	case "dgop.gpu":
		return util.GetGPUInfo()
	case "dgop.hardware":
		return util.GetSystemHardware()
	case "dgop.modules":
		return util.GetModules()
	case "dgop.process":
		pid, err := params.Int(p, "pid")
		if err != nil || pid <= 0 {
			return nil, errors.New("pid is required")
		}
		return util.GetProcessDetail(int32(pid))
	}
	return nil, fmt.Errorf("unknown method: %s", method)
}

// usageOnly names the modules, cpu or memory, of which only usage is needed. The first CPU sample is always a full one.
func meta(ctx context.Context, modules []string, p gops.MetaParams, usageOnly []string) (*models.MetaInfo, error) {
	var cpu *models.CPUInfo
	var memory *models.MemoryInfo
	rest := slices.DeleteFunc(slices.Clone(modules), func(module string) bool {
		if !slices.Contains(usageOnly, module) {
			return false
		}
		var err error
		switch {
		case module == "cpu" && p.CPUCursor != "":
			cpu, err = usage.cpu(p.CPUCursor)
		case module == "memory":
			memory, err = usage.memory()
		default:
			return false
		}
		return err == nil
	})

	info, err := util.GetMeta(ctx, rest, p)
	if err != nil {
		return nil, err
	}
	if cpu != nil {
		info.CPU = cpu
	}
	if memory != nil {
		info.Memory = memory
	}
	return info, nil
}

func metaParamsFrom(p map[string]any) gops.MetaParams {
	return gops.MetaParams{
		SortBy:               gops.ProcSortBy(params.StringOpt(p, "sort", string(gops.SortByCPU))),
		ProcLimit:            params.IntOpt(p, "limit", 20),
		EnableCPU:            !params.BoolLoose(p, "noCpu"),
		MergeChildren:        params.BoolOpt(p, "mergeChildren", true),
		GPUPciIds:            params.StringSlice(p, "gpuPciIds"),
		CPUCursor:            params.StringOpt(p, "cpuCursor", ""),
		ProcCursor:           params.StringOpt(p, "procCursor", ""),
		NetRateCursor:        params.StringOpt(p, "netRateCursor", ""),
		DiskRateCursor:       params.StringOpt(p, "diskRateCursor", ""),
		GPUCursor:            params.StringOpt(p, "gpuCursor", ""),
		NetRateAllInterfaces: params.BoolLoose(p, "netRateAllInterfaces"),
	}
}
