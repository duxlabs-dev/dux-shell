package coredump

import (
	"path/filepath"
	"regexp"
	"slices"
	"strings"
)

type interpreter struct {
	name   *regexp.Regexp
	code   string
	values []string
}

var interpreters = []interpreter{
	{regexp.MustCompile(`^(python|pypy)[\d.]*$`), "c", []string{"-W", "-X"}},
	{regexp.MustCompile(`^(sh|bash|dash|zsh|ksh|fish)$`), "c", []string{"-o", "-O", "--rcfile", "--init-file"}},
	{regexp.MustCompile(`^(node|nodejs|electron)[\d.-]*$`), "ep", []string{"-r", "--require", "--import"}},
	{regexp.MustCompile(`^java$`), "", []string{"-cp", "-classpath", "--class-path", "-p", "--module-path", "--add-modules"}},
	{regexp.MustCompile(`^perl[\d.]*$`), "eE", nil},
	{regexp.MustCompile(`^ruby[\d.]*$`), "e", nil},
	{regexp.MustCompile(`^gjs(-console)?$`), "c", []string{"-I"}},
}

// File names that say nothing about the app, unlike the directory they are in.
var genericScripts = []string{"app.asar", "app", "resources", "src", "dist", "main.js", "index.js", "main.py", "__main__.py"}

var (
	quotedArg    = regexp.MustCompile(`\$'(?:[^'\\]|\\.)*'|"(?:[^"\\]|\\.)*"|\S+`)
	shortOptions = regexp.MustCompile(`^-[a-zA-Z]+$`)
)

func findInterpreter(program string) *interpreter {
	i := slices.IndexFunc(interpreters, func(in interpreter) bool { return in.name.MatchString(program) })
	if i < 0 {
		return nil
	}
	return &interpreters[i]
}

func addScript(crash *Crash, cmdline string) {
	if in := findInterpreter(programName(*crash)); in != nil {
		crash.Script = in.scriptName(cmdline)
	}
}

// scriptName returns what the interpreter was running, or nothing when the command line does not tell.
func (in *interpreter) scriptName(cmdline string) string {
	args := quotedArg.FindAllString(cmdline, -1)
	for i := 1; i < len(args); i++ {
		arg := unquote(args[i])
		switch {
		case slices.Contains(in.values, arg):
			i++
		case in.takesCode(arg):
			return ""
		case !strings.HasPrefix(arg, "-"):
			return appName(arg)
		}
	}
	return ""
}

func (in *interpreter) takesCode(arg string) bool {
	if slices.Contains([]string{"--eval", "--command"}, arg) {
		return true
	}
	return in.code != "" && shortOptions.MatchString(arg) && strings.ContainsAny(arg[len(arg)-1:], in.code)
}

func unquote(arg string) string {
	return strings.ReplaceAll(strings.Trim(arg, `$'"`), `\`, "")
}

func appName(script string) string {
	path := filepath.Clean(script)
	for slices.Contains(genericScripts, filepath.Base(path)) && filepath.Dir(path) != path {
		path = filepath.Dir(path)
	}
	if name := filepath.Base(path); name != "." && name != ".." && name != "/" {
		return name
	}
	return ""
}
