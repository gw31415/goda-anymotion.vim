package kasane

import (
	"context"
	"reflect"
	"testing"

	"github.com/gw31415/goda-anymotion.vim/anymotion"
	gk "github.com/gw31415/goda-kasane"
)

func TestMatches(t *testing.T) {
	texts := []string{"今日は簡単", "abc"}
	got := Matches(texts, []gk.Result{
		{Key: "0", Tier: gk.TierWord, Cost: 3, Highlights: []gk.Highlight{{Field: "text", Start: 9, End: 15}}},
		{Key: "1", Tier: gk.TierPrefix, Cost: 0, Highlights: []gk.Highlight{{Field: "text", Start: 0, End: 2}}},
		{Key: "9"}, // unknown
		{Key: "1", Highlights: []gk.Highlight{{Field: "other", Start: 0, End: 1}}}, // no position
	})
	if len(got) != 2 {
		t.Fatalf("got %d matches: %+v", len(got), got)
	}
	if !reflect.DeepEqual(got[0].Positions, []int{3, 4}) || !reflect.DeepEqual(got[1].Positions, []int{0, 1}) {
		t.Fatalf("positions: %+v", got)
	}
	if !(got[0].Score > got[1].Score) {
		t.Fatalf("a lower tier must score higher: %+v", got)
	}
}

func TestEngine(t *testing.T) {
	ctx := context.Background()
	e := New(gk.Options{})
	items := []anymotion.Item{{Index: 0, Text: "foo bar"}, {Index: 1, Text: "今日は簡単な検索"}, {Index: 2, Text: "かんたんに探す"}}
	for round := 0; round < 2; round++ {
		s, err := e.Begin(ctx, items, e.Unit())
		if err != nil {
			t.Fatal(err)
		}
		ms, err := s.Match(ctx, "kantan")
		if err != nil {
			t.Fatal(err)
		}
		found := map[int][]int{}
		for _, m := range ms {
			found[m.Index] = m.Positions
		}
		// かんたん: the first 4 runes of item 2.
		if !reflect.DeepEqual(found[2], []int{0, 1, 2, 3}) {
			t.Fatalf("round %d: matches %+v", round, ms)
		}
		if err := s.Close(); err != nil {
			t.Fatal(err)
		}
		items = items[:3]
	}
}
