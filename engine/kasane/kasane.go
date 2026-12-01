// Package kasane is the engine of goda-anymotion.vim on kasane, the Japanese
// fuzzy search engine (romaji, kana and Migemo), linked into the binary by
// github.com/gw31415/goda-kasane (cgo).
//
// It is a module of its own so that the anymotion package needs no cgo.
package kasane

import (
	"context"
	"errors"
	"log"
	"math"
	"strconv"
	"strings"
	"sync"

	"github.com/gw31415/goda-anymotion.vim/anymotion"
	gk "github.com/gw31415/goda-kasane"
)

// The field of the text of an item.
const field = "text"

// DefaultResultLimit is the ResultLimit when Options.ResultLimit is 0: more
// than the items a screen shows.
const DefaultResultLimit = 2000

type engine struct {
	opts gk.Options

	// mu is held from Begin to Close: one jump at a time.
	mu     sync.Mutex
	once   sync.Once
	err    error
	engine *gk.Engine
	source *gk.Source

	// The engine without the dictionary, for a query whose terms Migemo
	// expands to too many words (a short romaji prefix such as "his"):
	// loaded by the first such query.
	fallbackOnce   sync.Once
	fallbackErr    error
	fallbackEngine *gk.Engine
	fallbackSource *gk.Source
}

// New returns the engine on kasane with {opts} (gk.Options of goda-kasane).
// The kasane engine (and its dictionary) is loaded by the first jump.
func New(opts gk.Options) anymotion.Engine {
	if opts.ResultLimit == 0 {
		opts.ResultLimit = DefaultResultLimit
	}
	return &engine{opts: opts}
}

func (e *engine) load() error {
	e.once.Do(func() {
		e.engine, e.err = gk.New(e.opts)
		if e.err != nil {
			log.Printf("kasane: %v", e.err)
			return
		}
		e.source, e.err = e.engine.Source("screen")
		if e.opts.Expander == gk.Migemo {
			log.Printf("kasane: loaded with the Migemo dictionary %s", e.opts.Dictionary)
		} else {
			log.Printf("kasane: loaded without a dictionary (expander %d)", e.opts.Expander)
		}
	})
	return e.err
}

func (e *engine) loadFallback() error {
	e.fallbackOnce.Do(func() {
		opts := e.opts
		opts.Expander = gk.RomanKana
		opts.Dictionary = ""
		e.fallbackEngine, e.fallbackErr = gk.New(opts)
		if e.fallbackErr != nil {
			return
		}
		e.fallbackSource, e.fallbackErr = e.fallbackEngine.Source("screen")
	})
	return e.fallbackErr
}

// Unit is "line": kasane gives the ranges that match in a line, so no word
// has to be cut out of Japanese text.
func (e *engine) Unit() string { return "line" }

func (e *engine) Begin(ctx context.Context, items []anymotion.Item, unit string) (anymotion.Session, error) {
	if err := e.load(); err != nil {
		return nil, err
	}
	e.mu.Lock()
	kitems := make([]gk.Item, len(items))
	texts := make([]string, len(items))
	for i, it := range items {
		kitems[i] = gk.Item{
			Key:    strconv.Itoa(it.Index),
			Fields: []gk.Field{gk.Text(field, it.Text)},
		}
		texts[i] = it.Text
	}
	if err := fill(e.source, kitems); err != nil {
		e.mu.Unlock()
		return nil, err
	}
	return &session{e: e, items: kitems, texts: texts}, nil
}

func fill(src *gk.Source, items []gk.Item) error {
	if _, err := src.Replace(gk.ReplaceAtomic, items); err != nil {
		return err
	}
	return src.SetState(gk.SourceReady, "")
}

type session struct {
	e      *engine
	items  []gk.Item
	texts  []string
	closed bool
	// The items are in the fallback engine too.
	filled bool
}

func (s *session) Match(ctx context.Context, query string) ([]anymotion.Match, error) {
	snap, err := s.e.engine.Search(ctx, query)
	if err != nil && s.e.opts.Expander == gk.Migemo && TooManyExpansions(err) {
		log.Printf("kasane: %q: %v; matched without the dictionary", query, err)
		snap, err = s.fallback(ctx, query)
	}
	if errors.Is(err, gk.ErrSuperseded) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	return Matches(s.texts, snap.Results), nil
}

func (s *session) fallback(ctx context.Context, query string) (*gk.Snapshot, error) {
	if err := s.e.loadFallback(); err != nil {
		return nil, err
	}
	if !s.filled {
		if err := fill(s.e.fallbackSource, s.items); err != nil {
			return nil, err
		}
		s.filled = true
	}
	return s.e.fallbackEngine.Search(ctx, query)
}

// TooManyExpansions reports whether kasane refused a query as one of its
// terms has more readings than it expands (the error has no type of its own
// in goda-kasane).
func TooManyExpansions(err error) bool {
	return err != nil && strings.Contains(err.Error(), "exceeded the expansion limit")
}

func (s *session) Close() error {
	if s.closed {
		return nil
	}
	s.closed = true
	s.e.mu.Unlock()
	return nil
}

// Matches converts the results of kasane into those of matchfuzzypos(): the
// byte ranges of the highlights into rune positions, the rank (Tier, then
// Cost, lower is better) into a score (higher is better).
func Matches(texts []string, results []gk.Result) []anymotion.Match {
	ms := make([]anymotion.Match, 0, len(results))
	for _, r := range results {
		idx, err := strconv.Atoi(r.Key)
		if err != nil || idx < 0 || idx >= len(texts) {
			continue
		}
		var ranges [][2]int
		for _, h := range r.Highlights {
			if h.Field == field && h.ValueIndex == 0 {
				ranges = append(ranges, [2]int{h.Start, h.End})
			}
		}
		pos := anymotion.RunePositions(texts[idx], ranges)
		if len(pos) == 0 {
			continue
		}
		ms = append(ms, anymotion.Match{
			Index:     idx,
			Positions: pos,
			Score:     -(float64(r.Tier)*float64(math.MaxUint32+1) + float64(r.Cost)),
		})
	}
	return ms
}
