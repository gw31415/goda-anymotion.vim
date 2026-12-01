package anymotion

import (
	"context"
	"reflect"
	"strings"
	"testing"
)

func TestRunePositions(t *testing.T) {
	for _, c := range []struct {
		text   string
		ranges [][2]int
		want   []int
	}{
		{"abc", nil, []int{}},
		{"abcdef", [][2]int{{1, 3}, {4, 5}}, []int{1, 2, 4}},
		// "日本語 abc": 日 is bytes 0-2, 本 3-5, 語 6-8.
		{"日本語 abc", [][2]int{{3, 9}, {10, 12}}, []int{1, 2, 4, 5}},
		// A range starting inside a rune still covers it; overlaps once.
		{"日本語", [][2]int{{1, 4}, {0, 3}}, []int{0, 1}},
		{"ab", [][2]int{{-1, 99}}, []int{0, 1}},
	} {
		if got := RunePositions(c.text, c.ranges); !reflect.DeepEqual(got, c.want) {
			t.Errorf("RunePositions(%q, %v) = %v, want %v", c.text, c.ranges, got, c.want)
		}
	}
}

// prefix matches the items starting with the query.
type prefix struct{ begun, closed int }

type prefixSession struct {
	e     *prefix
	items []Item
}

func (e *prefix) Unit() string { return "word" }

func (e *prefix) Begin(ctx context.Context, items []Item, unit string) (Session, error) {
	e.begun++
	return &prefixSession{e, items}, nil
}

func (s *prefixSession) Match(ctx context.Context, query string) ([]Match, error) {
	var ms []Match
	for _, it := range s.items {
		if strings.HasPrefix(it.Text, query) {
			pos := make([]int, len([]rune(query)))
			for i := range pos {
				pos[i] = i
			}
			ms = append(ms, Match{Index: it.Index, Positions: pos, Score: float64(-it.Index)})
		}
	}
	return ms, nil
}

func (s *prefixSession) Close() error { s.e.closed++; return nil }

func TestPlugin(t *testing.T) {
	ctx := context.Background()
	e := &prefix{}
	p := Plugin(map[string]Engine{"prefix": e})
	h := p.Handlers()
	if v, ok := p.(interface{ ScriptVersion() int }); !ok || v.ScriptVersion() != ScriptVersion {
		t.Fatal("not a ScriptVersioner")
	}

	if u, err := h["unit"](ctx, nil, []any{"prefix"}); err != nil || u != "word" {
		t.Fatalf("unit = %v, %v", u, err)
	}
	for m, args := range map[string][]any{
		"unit":  {"nope"},
		"begin": {"nope", []any{}, "word"},
	} {
		if _, err := h[m](ctx, nil, args); err == nil || !strings.Contains(err.Error(), "it has: prefix") {
			t.Fatalf("%s of an unknown engine: %v", m, err)
		}
	}
	if _, err := h["match"](ctx, nil, []any{"prefix", "foo"}); err == nil {
		t.Fatal("match before begin: no error")
	}
	if _, err := h["begin"](ctx, nil, []any{"prefix", []any{"foo", "bar", "foobar"}, "word"}); err != nil {
		t.Fatal(err)
	}
	got, err := h["match"](ctx, nil, []any{"prefix", "foo"})
	if err != nil {
		t.Fatal(err)
	}
	want := []any{
		[]any{0, 2},
		[]any{[]any{0, 1, 2}, []any{0, 1, 2}},
		[]any{0.0, -2.0},
	}
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("match = %#v, want %#v", got, want)
	}
	// The next begin closes the session of the previous jump.
	if _, err := h["begin"](ctx, nil, []any{"prefix", []any{"x"}, "word"}); err != nil {
		t.Fatal(err)
	}
	if e.begun != 2 || e.closed != 1 {
		t.Fatalf("begun %d, closed %d", e.begun, e.closed)
	}
	if err := p.(interface{ Close(context.Context) error }).Close(ctx); err != nil || e.closed != 2 {
		t.Fatalf("Close: %v, closed %d", err, e.closed)
	}
}
