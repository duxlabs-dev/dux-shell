package coredump

type Crash struct {
	ID          string `json:"id"`
	Exe         string `json:"exe,omitempty"`
	Comm        string `json:"comm"`
	PID         int    `json:"pid"`
	Interpreter bool   `json:"interpreter,omitempty"`
	Script      string `json:"script,omitempty"`
	// Signal is 0 when systemd-coredump left no metadata on the file.
	Signal     int    `json:"signal"`
	SignalName string `json:"signalName,omitempty"`
	Timestamp  int64  `json:"timestamp"`
	Count      int    `json:"count"`
}

type State struct {
	Crashes []Crash `json:"crashes"`
	// Debuginfod tells whether symbols can be looked up
	Debuginfod bool `json:"debuginfod"`
}

type History struct {
	Crashes []Crash `json:"crashes"`
}

type IssueTracker struct {
	URL string `json:"url"`
}

type Symbol struct {
	Name   string `json:"name,omitempty"`
	Source string `json:"source,omitempty"`
}

type Symbols struct {
	// Frames by address, as written in the report
	Frames map[string]Symbol `json:"frames"`
}

type Report struct {
	Report string `json:"report"`
}
