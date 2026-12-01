// Package anymotion is the Go side of goda-anymotion.vim: it serves the
// engines "goda:<name>" of the Vim script to the editor, as the goda.vim
// plugin "anymotion".
//
// A configuration module of the user builds the binary (see config/main.go):
//
//	func main() {
//		host.Main(anymotion.Plugin(map[string]anymotion.Engine{
//			"kasane": kasane.New(goda_kasane.Options{}),
//		}))
//	}
//
// and the Vim script uses it with goda_anymotion#jump(#{engine: 'goda:kasane'}).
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

// ScriptVersion goes with s:version of autoload/goda_anymotion/engine/goda.vim:
// bump both when the requests change.
const ScriptVersion = 1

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

// Options are those of one jump.
type Options struct {
	// Unit is "word" (an item is a word) or "line" (an item is a line).
	Unit string
	// Engine are the engine_opts of the Vim script, as they are.
	Engine map[string]any
}

// Engine starts a Session for each jump.
type Engine interface {
	Begin(ctx context.Context, items []Item, opts Options) (Session, error)
}

// Session matches the queries typed during one jump, on the items given to
// Begin.
type Session interface {
	Match(ctx context.Context, query string) ([]Match, error)
	Close() error
}

type plugin struct {
	engines map[string]Engine

	mu       sync.Mutex
	next     int
	sessions map[int]Session
}

// Plugin returns the goda.vim plugin "anymotion" serving {engines}: the
// engine "goda:<name>" of the Vim script is engines[name].
func Plugin(engines map[string]Engine) sdk.Plugin {
	return &plugin{engines: engines, sessions: map[int]Session{}}
}

func (p *plugin) Name() string { return "anymotion" }

func (p *plugin) ScriptVersion() int { return ScriptVersion }

func (p *plugin) Handlers() map[string]sdk.Handler {
	return map[string]sdk.Handler{
		"status": p.status,
		"begin":  p.begin,
		"match":  p.match,
		"end":    p.end,
	}
}

// status is "" when the configuration is valid, why not otherwise.
func (p *plugin) status(ctx context.Context, h sdk.Host, params []any) (any, error) {
	if len(p.engines) == 0 {
		return "no engine: give anymotion.Plugin() at least one", nil
	}
	for name, e := range p.engines {
		if e == nil {
			return fmt.Sprintf("engine %q is nil", name), nil
		}
	}
	return "", nil
}

func (p *plugin) names() string {
	names := make([]string, 0, len(p.engines))
	for name := range p.engines {
		names = append(names, name)
	}
	sort.Strings(names)
	return strings.Join(names, ", ")
}

type beginOptions struct {
	Unit string         `json:"unit"`
	Opts map[string]any `json:"opts"`
}

// begin(engine, texts, opts) -> session
func (p *plugin) begin(ctx context.Context, h sdk.Host, params []any) (any, error) {
	var (
		name  string
		texts []string
		opts  beginOptions
	)
	if err := sdk.DecodeArgs(params, &name, &texts, &opts); err != nil {
		return nil, err
	}
	e, ok := p.engines[name]
	if !ok {
		return nil, fmt.Errorf("no engine %q in the binary (it has: %s)", name, p.names())
	}
	items := make([]Item, len(texts))
	for i, t := range texts {
		items[i] = Item{Index: i, Text: t}
	}
	s, err := e.Begin(ctx, items, Options{Unit: opts.Unit, Engine: opts.Opts})
	if err != nil {
		return nil, fmt.Errorf("engine %q: %w", name, err)
	}
	p.mu.Lock()
	defer p.mu.Unlock()
	p.next++
	p.sessions[p.next] = s
	return p.next, nil
}

func (p *plugin) session(id int) (Session, error) {
	p.mu.Lock()
	defer p.mu.Unlock()
	s, ok := p.sessions[id]
	if !ok {
		return nil, fmt.Errorf("no session %d", id)
	}
	return s, nil
}

// match(session, query) -> [indexes, positions, scores]
func (p *plugin) match(ctx context.Context, h sdk.Host, params []any) (any, error) {
	var (
		id    int
		query string
	)
	if err := sdk.DecodeArgs(params, &id, &query); err != nil {
		return nil, err
	}
	s, err := p.session(id)
	if err != nil {
		return nil, err
	}
	matches, err := s.Match(ctx, query)
	if err != nil {
		return nil, err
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

// end(session)
func (p *plugin) end(ctx context.Context, h sdk.Host, params []any) (any, error) {
	var id int
	if err := sdk.DecodeArgs(params, &id); err != nil {
		return nil, err
	}
	p.mu.Lock()
	s, ok := p.sessions[id]
	delete(p.sessions, id)
	p.mu.Unlock()
	if !ok {
		return nil, nil
	}
	return nil, s.Close()
}

// Close closes the sessions left open (sdk.Closer).
func (p *plugin) Close(ctx context.Context) error {
	p.mu.Lock()
	defer p.mu.Unlock()
	var errs []error
	for id, s := range p.sessions {
		errs = append(errs, s.Close())
		delete(p.sessions, id)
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
