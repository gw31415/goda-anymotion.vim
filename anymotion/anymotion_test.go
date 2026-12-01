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
type prefix struct{ closed int }

type prefixSession struct {
	e     *prefix
	items []Item
}

func (e *prefix) Begin(ctx context.Context, items []Item, opts Options) (Session, error) {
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

	if st, err := h["status"](ctx, nil, nil); err != nil || st != "" {
		t.Fatalf("status = %v, %v", st, err)
	}
	if _, err := h["begin"](ctx, nil, []any{"nope", []any{}, map[string]any{}}); err == nil ||
		!strings.Contains(err.Error(), "it has: prefix") {
		t.Fatalf("begin of an unknown engine: %v", err)
	}
	sid, err := h["begin"](ctx, nil, []any{"prefix", []any{"foo", "bar", "foobar"},
		map[string]any{"unit": "word", "opts": map[string]any{}}})
	if err != nil {
		t.Fatal(err)
	}
	got, err := h["match"](ctx, nil, []any{sid, "foo"})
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
	if _, err := h["end"](ctx, nil, []any{sid}); err != nil || e.closed != 1 {
		t.Fatalf("end: %v, closed %d", err, e.closed)
	}
	if _, err := h["match"](ctx, nil, []any{sid, "foo"}); err == nil {
		t.Fatal("match after end: no error")
	}

	if st, _ := Plugin(nil).Handlers()["status"](ctx, nil, nil); st == "" {
		t.Fatal("status of a plugin without engines is empty")
	}
}
