// Package anymotion is the Go side of goda-anymotion.vim: it serves the
// engines "goda:<name>" of the Vim script to the editor, as the goda.vim
// plugin "anymotion".
//
// A configuration module of the user builds the binary (see config/main.go):
//
//	func main() {
//		host.Main(anymotion.Plugin(map[string]anymotion.Engine{
//			"myengine": myengine.New(),
//		}))
//	}
//
// and the Vim script uses it with let g:goda_anymotion#engine = 'goda:myengine'.
package anymotion

import (
	"context"
	"errors"
	"fmt"
	"sort"
	"strings"
	"sync"
	"unicode/utf8"

	"github.com/Shougo/goda.vim/sdk"
)

// ScriptVersion goes with s:version of
// autoload/goda_anymotion/internal/goda.vim: bump both when the requests
// change.
const ScriptVersion = 4

// Item is one item to match: a word or a line on the screen.
type Item struct {
	// Index is the index of the item in the list the editor sent.
	Index int
	Text  string
}

// Match is one item that matches, as an element of the result of
// matchfuzzypos().
type Match struct {
	Index int // Item.Index
	// Positions are the 0-based character (rune) indexes matched in the text.
	Positions []int
	// Score: higher is better.
	Score float64
}

// Engine starts a Session for each jump.
type Engine interface {
	// Unit is the unit of the items the engine is made for, unless the
	// jump says another: "word" (an item is a word) or "line" (a line).
	Unit() string
	Begin(ctx context.Context, items []Item, unit string) (Session, error)
}

// Configurable is an Engine that takes options from the editor:
// g:goda_anymotion#engine_params (or {params} of goda_anymotion#jump()), a
// Dictionary the plugin passes as it is. Configure is called before each
// Begin; what the params mean, and which are valid, is up to the engine.
type Configurable interface {
	Configure(params map[string]any) error
}

// Session matches the queries typed during one jump, on the items given to
// Begin.
type Session interface {
	Match(ctx context.Context, query string) ([]Match, error)
	Close() error
}

type plugin struct {
	engines map[string]Engine

	mu sync.Mutex
	// sessions holds the session of the last jump of each engine. A jump
	// holds the screen, so there is one at a time; the next Begin of the
	// engine, or Close, ends it.
	sessions map[string]Session
}

// Plugin returns the goda.vim plugin "anymotion" serving {engines}: the
// engine "goda:<name>" of the Vim script is engines[name].
func Plugin(engines map[string]Engine) sdk.Plugin {
	return &plugin{engines: engines, sessions: map[string]Session{}}
}

func (p *plugin) Name() string { return "anymotion" }

func (p *plugin) ScriptVersion() int { return ScriptVersion }

func (p *plugin) Handlers() map[string]sdk.Handler {
	return map[string]sdk.Handler{
		"unit":  p.unit,
		"begin": p.begin,
		"match": p.match,
	}
}

func (p *plugin) engine(name string) (Engine, error) {
	e, ok := p.engines[name]
	if !ok || e == nil {
		names := make([]string, 0, len(p.engines))
		for n := range p.engines {
			names = append(names, n)
		}
		sort.Strings(names)
		return nil, fmt.Errorf("no engine %q in the binary (it has: %s)", name, strings.Join(names, ", "))
	}
	return e, nil
}

// unit(engine) -> "word" | "line"
func (p *plugin) unit(ctx context.Context, h sdk.Host, params []any) (any, error) {
	var name string
	if err := sdk.DecodeArgs(params, &name); err != nil {
		return nil, err
	}
	e, err := p.engine(name)
	if err != nil {
		return nil, err
	}
	u := e.Unit()
	if u != "word" && u != "line" {
		return nil, fmt.Errorf("engine %q: Unit() is %q, not \"word\" or \"line\"", name, u)
	}
	return u, nil
}

// begin(engine, texts, unit [, opts]); opts: #{params: the engine's own}
func (p *plugin) begin(ctx context.Context, h sdk.Host, params []any) (any, error) {
	var (
		name  string
		texts []string
		unit  string
		opts  struct {
			Params map[string]any `json:"params"`
		}
	)
	if err := sdk.DecodeArgs(params, &name, &texts, &unit, sdk.Optional(&opts)); err != nil {
		return nil, err
	}
	e, err := p.engine(name)
	if err != nil {
		return nil, err
	}
	p.mu.Lock()
	defer p.mu.Unlock()
	if old, ok := p.sessions[name]; ok {
		delete(p.sessions, name)
		if err := old.Close(); err != nil {
			return nil, fmt.Errorf("engine %q: %w", name, err)
		}
	}
	if c, ok := e.(Configurable); ok {
		ps := opts.Params
		if ps == nil {
			ps = map[string]any{}
		}
		if err := c.Configure(ps); err != nil {
			return nil, fmt.Errorf("engine %q: %w", name, err)
		}
	}
	items := make([]Item, len(texts))
	for i, t := range texts {
		items[i] = Item{Index: i, Text: t}
	}
	s, err := e.Begin(ctx, items, unit)
	if err != nil {
		return nil, fmt.Errorf("engine %q: %w", name, err)
	}
	p.sessions[name] = s
	return nil, nil
}

// match(engine, query) -> [indexes, positions, scores]
func (p *plugin) match(ctx context.Context, h sdk.Host, params []any) (any, error) {
	var name, query string
	if err := sdk.DecodeArgs(params, &name, &query); err != nil {
		return nil, err
	}
	p.mu.Lock()
	s, ok := p.sessions[name]
	p.mu.Unlock()
	if !ok {
		return nil, fmt.Errorf("engine %q: match before begin", name)
	}
	matches, err := s.Match(ctx, query)
	if err != nil {
		return nil, fmt.Errorf("engine %q: %w", name, err)
	}
	indexes := make([]any, len(matches))
	positions := make([]any, len(matches))
	scores := make([]any, len(matches))
	for i, m := range matches {
		pos := make([]any, len(m.Positions))
		for j, c := range m.Positions {
			pos[j] = c
		}
		indexes[i] = m.Index
		positions[i] = pos
		scores[i] = m.Score
	}
	return []any{indexes, positions, scores}, nil
}

// Close ends the sessions left (sdk.Closer).
func (p *plugin) Close(ctx context.Context) error {
	p.mu.Lock()
	defer p.mu.Unlock()
	var errs []error
	for name, s := range p.sessions {
		errs = append(errs, s.Close())
		delete(p.sessions, name)
	}
	return errors.Join(errs...)
}

// RunePositions converts the byte ranges [start, end) of text into the
// sorted, distinct 0-based rune indexes they cover: for engines that find
// bytes, to give positions as matchfuzzypos() does.
func RunePositions(text string, ranges [][2]int) []int {
	if len(ranges) == 0 {
		return []int{}
	}
	covered := make([]bool, len(text)+1)
	for _, r := range ranges {
		start, end := max(r[0], 0), min(r[1], len(text))
		for b := start; b < end; b++ {
			covered[b] = true
		}
	}
	pos := []int{}
	i := 0
	for b := 0; b < len(text); i++ {
		_, size := utf8.DecodeRuneInString(text[b:])
		for k := b; k < b+size; k++ {
			if covered[k] {
				pos = append(pos, i)
				break
			}
		}
		b += size
	}
	return pos
}
