# goda-anymotion.vim

Jump to a word seen on the screen, in any window of the tab page: type lower
case letters to narrow the words down, then the upper case label of the one
to jump to. A replacement for fuzzy-motion.vim on
[goda.vim](https://github.com/Shougo/goda.vim).

The matcher is pluggable: a function called as `matchfuzzypos()` (the
default is `matchfuzzypos()` itself), or an engine linked into the goda
binary, such as [kasane](https://github.com/gw31415/kasane) through
[goda-kasane](https://github.com/gw31415/goda-kasane), which reads romaji as
Japanese (kana, and kanji with a Migemo dictionary).

```vim
nnoremap s <Cmd>call goda_anymotion#jump()<CR>
" Japanese, with the engine kasane of your goda binary:
let g:goda_anymotion#engine = 'goda:kasane'
```

Requires goda.vim, and Vim 9.1+ or Neovim 0.11+. See
[`:help goda_anymotion`](doc/goda_anymotion.txt), and
[docs/design.md](docs/design.md) for the design (in Japanese).

## Tests

```sh
test/run.py vim       # or nvim: e2e in a pseudo terminal
go test ./...         # the anymotion package
(cd engine/kasane && go test ./...)
```

With `GODA_ANYMOTION_GODA=/path/to/goda.vim` and `GODA_ANYMOTION_BIN=` a
binary built from `config/`, `test/run.py` also tests `goda:kasane`.
