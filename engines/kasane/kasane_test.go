package kasane

import (
	"context"
	"reflect"
	"testing"

	"github.com/gw31415/goda-anymotion.vim/anymotion"
	gk "github.com/gw31415/kasane/go"
)

// positions runs {query} on the lines of a jump: the positions by line.
func positions(t *testing.T, e anymotion.Engine, lines []string, query string) map[int][]int {
	t.Helper()
	items := make([]anymotion.Item, len(lines))
	for i, l := range lines {
		items[i] = anymotion.Item{Index: i, Text: l}
	}
	s, err := e.Begin(context.Background(), items, e.Unit())
	if err != nil {
		t.Fatal(err)
	}
	defer s.Close()
	ms, err := s.Match(context.Background(), query)
	if err != nil {
		t.Fatalf("%s: %v", query, err)
	}
	got := map[int][]int{}
	for _, m := range ms {
		got[m.Index] = append(got[m.Index], m.Positions...)
	}
	return got
}

func TestRomajiReachesKana(t *testing.T) {
	e := New(gk.Options{})
	if u := e.Unit(); u != "line" {
		t.Fatalf("unit %q", u)
	}
	// Twice: a jump after another.
	for range 2 {
		got := positions(t, e, []string{"foo bar", "今日は簡単な検索", "かんたんに探す"}, "kantan")
		if !reflect.DeepEqual(got[2], []int{0, 1, 2, 3}) {
			t.Fatalf("%v", got)
		}
	}
}

// Every occurrence in a line is in the positions, not its best one only.
func TestEveryOccurrence(t *testing.T) {
	got := positions(t, New(gk.Options{}), []string{"かんたんな foo かんたんに bar かんたん"}, "kantan")
	want := map[int][]int{0: {0, 1, 2, 3, 10, 11, 12, 13, 20, 21, 22, 23}}
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("%v", got)
	}
}

// params.romaji replaces the readings of its keys; a change reloads the
// engine; a rule with a rest is refused.
func TestParamsRomaji(t *testing.T) {
	e := New(gk.Options{})
	c := e.(anymotion.Configurable)
	lines := []string{"かきゃく", "こ"}
	if got := positions(t, e, lines, "cacnaku"); len(got) != 0 {
		t.Fatalf("standard table: %v", got)
	}
	if err := c.Configure(map[string]any{"romaji": map[string]any{"ca": "か", "cna": []any{"きゃ", ""}}}); err != nil {
		t.Fatal(err)
	}
	if got := positions(t, e, lines, "cacnaku"); !reflect.DeepEqual(got[0], []int{0, 1, 2, 3}) {
		t.Fatalf("params: %v", got)
	}
	if err := c.Configure(map[string]any{}); err != nil {
		t.Fatal(err)
	}
	if got := positions(t, e, lines, "cacnaku"); len(got) != 0 {
		t.Fatalf("params removed: %v", got)
	}
	for _, bad := range []any{"x", map[string]any{"ca": []any{"か", "x"}}, map[string]any{"ca": 1}} {
		if err := c.Configure(map[string]any{"romaji": bad}); err == nil {
			t.Fatalf("accepted %v", bad)
		}
	}
}
