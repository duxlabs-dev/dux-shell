package locale

import (
	"reflect"
	"testing"
)

func TestBuildEntries(t *testing.T) {
	got, err := buildEntries(map[string]string{"LANG": "en_US.UTF-8", "LC_TIME": "nl_NL.UTF-8", "LC_PAPER": ""})
	if err != nil {
		t.Fatal(err)
	}
	if want := []string{"LANG=en_US.UTF-8", "LC_TIME=nl_NL.UTF-8"}; !reflect.DeepEqual(got, want) {
		t.Fatalf("got %v, want %v", got, want)
	}
	for _, bad := range []map[string]string{{"PATH": "x"}, {"LANG": "a=b"}} {
		if _, err := buildEntries(bad); err == nil {
			t.Fatalf("expected error for %v", bad)
		}
	}
}

func TestParseLocale(t *testing.T) {
	got := parseLocale([]string{"LANG=en_US.UTF-8", "LC_TIME=nl_NL.UTF-8", "junk"})
	want := map[string]string{"LANG": "en_US.UTF-8", "LC_TIME": "nl_NL.UTF-8"}
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("got %v, want %v", got, want)
	}
}

func TestParseLocaleList(t *testing.T) {
	got := parseLocaleList("C\nPOSIX\nnl_NL.utf8\nen_US.utf8\nen_US.utf8\n\n")
	if want := []string{"en_US.utf8", "nl_NL.utf8"}; !reflect.DeepEqual(got, want) {
		t.Fatalf("got %v, want %v", got, want)
	}
}
