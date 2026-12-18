package umbrielconf

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func writeConfigTestFile(t *testing.T, path, content string) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(path, []byte(content), 0o644); err != nil {
		t.Fatal(err)
	}
}

func TestIncludeFilesRequiredBeforeOptionalAndQuotedForms(t *testing.T) {
	content := `[general]
xwayland = true

[include.optional] # optional includes
files = [
  "optional.toml", # note
]

[include]
files = ["required.toml"]

[other]
files = ["ignored.toml"]
`
	got := IncludeFiles(content)
	want := []string{"required.toml", "optional.toml"}
	if strings.Join(got, ",") != strings.Join(want, ",") {
		t.Fatalf("IncludeFiles = %v, want %v", got, want)
	}

	cases := []string{
		"[include.\"optional\"]\nfiles = [\"opt.toml\"]\n",
		"[include]\noptional.files = [\"opt.toml\"]\n",
		"[\"include\".\"optional\"]\n\"files\" = [\"opt.toml\"]\n",
		"[include]\noptional . files = [\n  \"opt.toml\",\n]\n",
	}
	for _, content := range cases {
		got := IncludeFiles(content)
		if len(got) != 1 || got[0] != "opt.toml" {
			t.Errorf("IncludeFiles(%q) = %v, want [opt.toml]", content, got)
		}
	}
}

func TestWalkFilesFollowsDeduplicatesCyclesAndMissing(t *testing.T) {
	dir := t.TempDir()
	mainPath := filepath.Join(dir, "config.toml")
	writeConfigTestFile(t, mainPath, `[include]
files = ["a.toml", "a.toml", "missing-optional.toml", "ext.toml"]

[include.optional]
files = ["$DMS_TEST_DIR/env.toml"]
`)
	writeConfigTestFile(t, filepath.Join(dir, "a.toml"), `[include]
files = ["b.toml"]
`)
	writeConfigTestFile(t, filepath.Join(dir, "b.toml"), `[include]
files = ["a.toml"]
`)
	envDir := filepath.Join(dir, "envdir")
	writeConfigTestFile(t, filepath.Join(envDir, "env.toml"), "[general]\nxwayland = false\n")
	writeConfigTestFile(t, filepath.Join(dir, "ext.toml"), "[general]\nxwayland = true\n")

	t.Setenv("DMS_TEST_DIR", envDir)
	// Relative includes resolve against the including file's directory.
	writeConfigTestFile(t, filepath.Join(dir, "relative.toml"), "[include]\nfiles = [\"ext.toml\"]\n")

	var order []string
	contents := map[string]string{}
	WalkFiles(mainPath, func(absPath, content string) {
		rel, err := filepath.Rel(dir, absPath)
		if err != nil {
			rel = absPath
		}
		order = append(order, rel)
		contents[absPath] = content
	})
	wantOrder := []string{"b.toml", "a.toml", "missing-optional.toml", "ext.toml", filepath.ToSlash(filepath.Join(filepath.Base(envDir), "env.toml")), "config.toml"}
	if strings.Join(order, ",") != strings.Join(wantOrder, ",") {
		t.Fatalf("walk order = %v, want %v", order, wantOrder)
	}
	if contents[filepath.Join(dir, "missing-optional.toml")] != "" {
		t.Errorf("missing include should be visited with empty content")
	}
	if contents[filepath.Join(dir, "a.toml")] == "" || contents[filepath.Join(dir, "b.toml")] == "" {
		t.Errorf("cycle members were not visited")
	}

	var relOrder []string
	WalkFiles(filepath.Join(dir, "relative.toml"), func(absPath, _ string) {
		rel, _ := filepath.Rel(dir, absPath)
		relOrder = append(relOrder, rel)
	})
	if strings.Join(relOrder, ",") != "ext.toml,relative.toml" {
		t.Errorf("relative walk order = %v", relOrder)
	}
}

func TestResolvePathRelativeTildeAndEnv(t *testing.T) {
	base := t.TempDir()
	home := t.TempDir()
	t.Setenv("HOME", home)
	t.Setenv("DMS_TEST_EXPAND", "/tmp/dms-expand-dir")

	got, err := ResolvePath(base, "sub/../file.toml")
	if err != nil {
		t.Fatal(err)
	}
	if got != filepath.Join(base, "file.toml") {
		t.Errorf("relative ResolvePath = %q", got)
	}

	got, err = ResolvePath(base, "~/tilde.toml")
	if err != nil {
		t.Fatal(err)
	}
	if got != filepath.Join(home, "tilde.toml") {
		t.Errorf("tilde ResolvePath = %q", got)
	}

	got, err = ResolvePath(base, "$DMS_TEST_EXPAND/env.toml")
	if err != nil {
		t.Fatal(err)
	}
	if got != "/tmp/dms-expand-dir/env.toml" {
		t.Errorf("env ResolvePath = %q", got)
	}
}

func TestIncludeFilesRootDottedFormsAndInlineIgnored(t *testing.T) {
	content := `include.files = ["required.toml"]
include.optional.files = [
  "optional.toml", # comment
]

[other]
files = ["ignored.toml"]
`
	got := IncludeFiles(content)
	if strings.Join(got, ",") != "required.toml,optional.toml" {
		t.Fatalf("root dotted includes = %v", got)
	}
	for _, content := range []string{
		"include = { optional = { files = [\"inline.toml\"] } }\n",
		"[include]\noptional = { files = [\"inline.toml\"] }\n",
		"include.optional = { files = [\"inline.toml\"] }\n",
	} {
		if got := IncludeFiles(content); len(got) != 0 {
			t.Errorf("inline include %q parsed as %v, want ignored", content, got)
		}
	}
}

func TestWalkFilesCanonicalizesSymlinksAndAvoidsLoops(t *testing.T) {
	dir := t.TempDir()
	mainPath := filepath.Join(dir, "config.toml")
	writeConfigTestFile(t, filepath.Join(dir, "dms", "rule.toml"), "[general]\nxwayland = true\n")
	if err := os.Symlink(filepath.Join(dir, "dms"), filepath.Join(dir, "alias")); err != nil {
		t.Fatal(err)
	}
	if err := os.Symlink(filepath.Join(dir, "dms", "rule.toml"), filepath.Join(dir, "rule-link.toml")); err != nil {
		t.Fatal(err)
	}
	if err := os.Symlink(".", filepath.Join(dir, "self")); err != nil {
		t.Fatal(err)
	}
	writeConfigTestFile(t, mainPath, `[include.optional]
files = ["dms/rule.toml", "alias/rule.toml", "rule-link.toml", "self/config.toml"]
`)
	var visited []string
	WalkFiles(mainPath, func(path, _ string) {
		rel, _ := filepath.Rel(dir, path)
		visited = append(visited, filepath.ToSlash(rel))
	})
	if strings.Join(visited, ",") != "dms/rule.toml,config.toml" {
		t.Fatalf("symlink walk visited %v, want rule once and config once", visited)
	}
}

func TestWalkFilesStopsAtUmbrielDepthLimit(t *testing.T) {
	dir := t.TempDir()
	for i := 0; i <= 35; i++ {
		next := ""
		if i < 35 {
			next = fmt.Sprintf("[include]\nfiles = [\"f%d.toml\"]\n", i+1)
		}
		writeConfigTestFile(t, filepath.Join(dir, fmt.Sprintf("f%d.toml", i)), next)
	}
	seen := map[string]bool{}
	count := 0
	WalkFiles(filepath.Join(dir, "f0.toml"), func(path, _ string) {
		seen[filepath.Base(path)] = true
		count++
	})
	if count != 33 {
		t.Fatalf("visited %d files, want 33 (depth 0..32)", count)
	}
	if !seen["f32.toml"] || seen["f33.toml"] {
		t.Fatalf("depth limit boundary wrong: f32=%v f33=%v", seen["f32.toml"], seen["f33.toml"])
	}
}

func TestCanonicalPathResolvesExistingPrefixOfMissingFile(t *testing.T) {
	dir := t.TempDir()
	real := filepath.Join(dir, "real")
	if err := os.MkdirAll(real, 0o755); err != nil {
		t.Fatal(err)
	}
	link := filepath.Join(dir, "link")
	if err := os.Symlink(real, link); err != nil {
		t.Fatal(err)
	}
	got := CanonicalPath(filepath.Join(link, "missing", "file.toml"))
	want := filepath.Join(real, "missing", "file.toml")
	if got != want {
		t.Errorf("CanonicalPath = %q, want %q", got, want)
	}
}
