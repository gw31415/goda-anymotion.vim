// A binary of goda-anymotion.vim for the tests (go test ./test): the engine
// "substr", in pure Go, matches every occurrence of the query in a line,
// ignoring case. Its params: #{replace: {from: to, ...}} rewrites the query
// first (the longest "from" first).
package main

import (
	"context"
	"fmt"
	"log"
	"sort"
	"strings"
	"sync"

	"github.com/Shougo/goda.vim/host"

	"github.com/gw31415/goda-anymotion.vim/anymotion"
)

func main() {
	host.Main(anymotion.Plugin(map[string]anymotion.Engine{
		"substr": &substr{},
	}))
}

type rule struct{ from, to string }

type substr struct {
	mu    sync.Mutex
	rules []rule
	once  sync.Once
}

func (e *substr) Unit() string { return "line" }

// Configure takes the params of the editor (anymotion.Configurable).
func (e *substr) Configure(params map[string]any) error {
	var rules []rule
	if r, ok := params["replace"]; ok {
		m, ok := r.(map[string]any)
		if !ok {
			return fmt.Errorf("params.replace must be a Dictionary: %v", r)
		}
		for from, to := range m {
			s, ok := to.(string)
			if !ok || from == "" {
				return fmt.Errorf("params.replace: %q must be a String", from)
			}
			rules = append(rules, rule{from, s})
		}
	}
	sort.Slice(rules, func(i, j int) bool { return len(rules[i].from) > len(rules[j].from) })
	e.mu.Lock()
	e.rules = rules
	e.mu.Unlock()
	log.Printf("substr: %d replace rules", len(rules))
	return nil
}

func (e *substr) Begin(ctx context.Context, items []anymotion.Item, unit string) (anymotion.Session, error) {
	e.once.Do(func() { log.Printf("substr: ready") })
	e.mu.Lock()
	defer e.mu.Unlock()
	return &session{items: items, rules: e.rules}, nil
}

type session struct {
	items []anymotion.Item
	rules []rule
}

func (s *session) rewrite(query string) string {
	var b strings.Builder
	for i := 0; i < len(query); {
		matched := false
		for _, r := range s.rules {
			if strings.HasPrefix(query[i:], r.from) {
				b.WriteString(r.to)
				i += len(r.from)
				matched = true
				break
			}
		}
		if !matched {
			b.WriteByte(query[i])
			i++
		}
	}
	return b.String()
}

func (s *session) Match(ctx context.Context, query string) ([]anymotion.Match, error) {
	q := []rune(strings.ToLower(s.rewrite(query)))
	if len(q) == 0 {
		return nil, nil
	}
	var ms []anymotion.Match
	for _, it := range s.items {
		text := []rune(strings.ToLower(it.Text))
		var pos []int
		for i := 0; i+len(q) <= len(text); {
			if string(text[i:i+len(q)]) == string(q) {
				for k := range q {
					pos = append(pos, i+k)
				}
				i += len(q)
			} else {
				i++
			}
		}
		if len(pos) > 0 {
			ms = append(ms, anymotion.Match{Index: it.Index, Positions: pos})
		}
	}
	return ms, nil
}

func (s *session) Close() error { return nil }
