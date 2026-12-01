// Package kasane is an engine of goda-anymotion.vim on kasane
// (https://github.com/gw31415/kasane), a Japanese fuzzy search engine:
// romaji and kana jump to Japanese. Register it in the configuration module:
//
//	import (
//		gk "github.com/gw31415/kasane/go"
//		"github.com/gw31415/goda-anymotion.vim/engines/kasane"
//	)
//
//	host.Main(anymotion.Plugin(map[string]anymotion.Engine{
//		"kasane": kasane.New(gk.Options{
//			ReadingDictionary: "/path/to/lindera-ipadic",
//		}),
//	}))
//
// The options of gk.Options are in the README of kasane/go. It needs cgo.
//
// Its params (g:goda_anymotion#engine_params): #{romaji: {key: kana}}, rules
// that replace what the romaji table of kasane gives for each key; a value
// may also be [kana, ""].
package kasane

import (
	"context"
	"errors"
	"fmt"
	"log"
	"math"
	"reflect"
	"sort"
	"strconv"
	"sync"

	"github.com/gw31415/goda-anymotion.vim/anymotion"
	gk "github.com/gw31415/kasane/go"
)

// The field of the text of an item.
const field = "text"

type engine struct {
	opts gk.Options

	// mu is held from Begin to Close (one jump at a time), and guards the
	// fields below.
	mu sync.Mutex
	// The romaji rules of the params, and those of the engines loaded: the
	// engines are loaded again when they differ.
	rules, loaded []gk.RomajiRule
	engine        *gk.Engine
	source        *gk.Source
}

// New returns the engine with {opts}. The kasane engine (and its
// dictionaries) is loaded by the first jump.
func New(opts gk.Options) anymotion.Engine {
	if opts.ResultLimit == 0 {
		opts.ResultLimit = 2000 // more than a screen shows
	}
	return &engine{opts: opts}
}

// Unit is "line": kasane gives the ranges that match in a line.
func (e *engine) Unit() string { return "line" }

// Configure reads the params (anymotion.Configurable).
func (e *engine) Configure(params map[string]any) error {
	var rules []gk.RomajiRule
	if v, ok := params["romaji"]; ok {
		table, ok := v.(map[string]any)
		if !ok {
			return fmt.Errorf("params.romaji must be a Dictionary: %v", v)
		}
		for key, v := range table {
			kana, ok := v.(string)
			if l, isList := v.([]any); isList && len(l) >= 1 && (len(l) == 1 || l[1] == "") {
				kana, ok = l[0].(string)
			}
			if !ok || key == "" || kana == "" {
				return fmt.Errorf("params.romaji: %q must be \"kana\" or [\"kana\", \"\"]: %v", key, v)
			}
			rules = append(rules, gk.RomajiRule{Op: gk.RomajiReplace, Key: key, Kana: []string{kana}})
		}
		sort.Slice(rules, func(i, j int) bool { return rules[i].Key < rules[j].Key })
	}
	e.mu.Lock()
	e.rules = rules
	e.mu.Unlock()
	return nil
}

func (e *engine) Begin(ctx context.Context, items []anymotion.Item, unit string) (anymotion.Session, error) {
	e.mu.Lock()
	if err := e.load(); err != nil {
		e.mu.Unlock()
		return nil, err
	}
	kitems := make([]gk.Item, len(items))
	texts := make([]string, len(items))
	for i, it := range items {
		kitems[i] = gk.Item{Key: strconv.Itoa(it.Index), Fields: []gk.Field{gk.Text(field, it.Text)}}
		texts[i] = it.Text
	}
	if err := fill(e.source, kitems); err != nil {
		e.mu.Unlock()
		return nil, err
	}
	return &session{e: e, texts: texts}, nil
}

// load loads the engine with the rules of the params, if not yet. e.mu is
// held.
func (e *engine) load() error {
	if e.engine != nil && reflect.DeepEqual(e.rules, e.loaded) {
		return nil
	}
	e.close()
	opts := e.opts
	opts.RomajiRules = append(append([]gk.RomajiRule(nil), e.opts.RomajiRules...), e.rules...)
	en, err := gk.New(opts)
	if err != nil {
		return err
	}
	src, err := en.Source("screen")
	if err != nil {
		en.Close()
		return err
	}
	e.engine, e.source, e.loaded = en, src, e.rules
	log.Printf("kasane: loaded (%d romaji rules of the params)", len(e.rules))
	return nil
}

// close closes the engines loaded. e.mu is held.
func (e *engine) close() {
	if e.source != nil {
		e.source.Close()
	}
	if e.engine != nil {
		e.engine.Close()
	}
	e.engine, e.source = nil, nil
}

func fill(src *gk.Source, items []gk.Item) error {
	if _, err := src.Replace(gk.ReplaceAtomic, items); err != nil {
		return err
	}
	return src.SetState(gk.SourceReady, "")
}

type session struct {
	e      *engine
	texts  []string
	closed bool
}

func (s *session) Match(ctx context.Context, query string) ([]anymotion.Match, error) {
	// Every occurrence in a line is a place to jump to.
	snap, err := s.e.engine.SearchWith(ctx, query, gk.AllOccurrences)
	if errors.Is(err, gk.ErrSuperseded) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	ms := make([]anymotion.Match, 0, len(snap.Results))
	for _, r := range snap.Results {
		idx, err := strconv.Atoi(r.Key)
		if err != nil || idx < 0 || idx >= len(s.texts) {
			continue
		}
		var ranges [][2]int
		for _, h := range r.Highlights {
			if h.Field == field && h.ValueIndex == 0 {
				ranges = append(ranges, [2]int{h.Start, h.End})
			}
		}
		if pos := anymotion.RunePositions(s.texts[idx], ranges); len(pos) > 0 {
			// The rank (Tier, then Cost; lower is better) as a score.
			score := -(float64(r.Tier)*float64(math.MaxUint32+1) + float64(r.Cost))
			ms = append(ms, anymotion.Match{Index: idx, Positions: pos, Score: score})
		}
	}
	return ms, nil
}

func (s *session) Close() error {
	if !s.closed {
		s.closed = true
		s.e.mu.Unlock()
	}
	return nil
}
