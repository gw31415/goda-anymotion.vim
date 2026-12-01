// The configuration module of goda-anymotion.vim: copy this directory to
// g:goda_anymotion#config_dir ("goda-anymotion" in stdpath('config') of
// Neovim, ~/.vim of Vim) and edit it. goda_anymotion#build() builds it.
package main

import (
	"github.com/Shougo/goda.vim/host"
	gk "github.com/gw31415/goda-kasane"

	"github.com/gw31415/goda-anymotion.vim/anymotion"
	"github.com/gw31415/goda-anymotion.vim/engine/kasane"
)

func main() {
	host.Main(anymotion.Plugin(map[string]anymotion.Engine{
		// goda_anymotion#jump(#{engine: 'goda:kasane'})
		"kasane": kasane.New(gk.Options{
			// Romaji is read as kana without a dictionary. For kanji, give
			// a Migemo compact dictionary:
			//   Expander:   gk.Migemo,
			//   Dictionary: "/path/to/migemo-compact-dict",
		}),
	}))
}
