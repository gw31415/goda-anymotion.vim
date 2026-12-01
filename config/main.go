// The configuration module of goda-anymotion.vim: copy this directory to
// g:goda_anymotion#config_dir ("goda-anymotion" in stdpath('config') of
// Neovim, ~/.vim of Vim) and edit it. goda_anymotion#build() builds it.
package main

import (
	"github.com/Shougo/goda.vim/host"

	"github.com/gw31415/goda-anymotion.vim/anymotion"
)

func main() {
	host.Main(anymotion.Plugin(map[string]anymotion.Engine{
		// The engines of the binary, by name: "goda:<name>" in
		// g:goda_anymotion#engine. For example:
		//   "myengine": myengine.New(myengine.Options{}),
		// and import the package of the engine.
	}))
}
