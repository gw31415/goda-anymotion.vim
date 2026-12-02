# goda-anymotion.vim

Jump to any word on the screen by typing a few letters of it, then its label.

![demo](demo/demo.gif)

- Every window of the tab page, floating windows included
- Pluggable matcher: `matchfuzzypos()` by default, or a Go engine linked into
  [goda.vim](https://github.com/Shougo/goda.vim)'s binary
- Japanese with an engine for it ([For Japanese](#for-japanese))
- Vim 9.1+ and Neovim 0.11+

## Quick start

Install it with [goda.vim](https://github.com/Shougo/goda.vim), and map a key.

[lazy.nvim](https://github.com/folke/lazy.nvim):

```lua
{
  'gw31415/goda-anymotion.vim',
  dependencies = { 'Shougo/goda.vim' },
  keys = { { 's', '<Cmd>call goda_anymotion#jump()<CR>' } },
}
```

[vim-plug](https://github.com/junegunn/vim-plug):

```vim
Plug 'Shougo/goda.vim'
Plug 'gw31415/goda-anymotion.vim'

nnoremap s <Cmd>call goda_anymotion#jump()<CR>
```

| Key | |
| --- | --- |
| `a-z` ... | Narrow the words down |
| `A-Z` | Jump to that label |
| `<CR>` | Jump to the best match |
| `<Esc>` | Cancel |

## For Japanese

照合するエンジンは差し替えられます。たとえば日本語向けの検索エンジン
[kasane](https://github.com/gw31415/kasane) を組み込むと、ローマ字で日本語の語に
飛べます(`nihongo` で「日本語」、`kanji` で「漢字」)。

<details>
<summary>kasane のセットアップ</summary>

Go と C コンパイラが要ります(Linux amd64/arm64、macOS arm64)。

1. 設定モジュール (main.go を持つ自分の Go モジュール) を作ります。dotfiles に
   置いておくと便利です。

   ```sh
   mkdir -p ~/.vim/goda-anymotion && cd ~/.vim/goda-anymotion   # Neovim: ~/.config/nvim/goda-anymotion
   go mod init goda-anymotion-config
   go get github.com/gw31415/goda-anymotion.vim@latest
   go get github.com/gw31415/kasane/go@latest
   ```

2. 漢字の読みに使う辞書 (Lindera IPADIC) を取ってきます。

   ```sh
   curl -LO https://github.com/lindera/lindera/releases/download/v7.2.0/lindera-ipadic-7.2.0.zip
   unzip lindera-ipadic-7.2.0.zip -d ~/.local/share
   ```

3. `main.go` を書きます。辞書は絶対パスで書きます。

   ```go
   package main

   import (
   	"github.com/Shougo/goda.vim/host"
   	gk "github.com/gw31415/kasane/go"

   	"github.com/gw31415/goda-anymotion.vim/anymotion"
   	"github.com/gw31415/goda-anymotion.vim/engines/kasane"
   )

   func main() {
   	host.Main(anymotion.Plugin(map[string]anymotion.Engine{
   		"kasane": kasane.New(gk.Options{
   			ReadingDictionary: "/home/you/.local/share/lindera-ipadic",
   			// ローマ字表を変えるとき (例: ca → か)
   			RomajiRules: []gk.RomajiRule{
   				{Op: gk.RomajiReplace, Key: "ca", Kana: []string{"か"}},
   			},
   		}),
   	}))
   }
   ```

   ```sh
   go mod tidy
   ```

4. エンジンを選びます。最初のジャンプでバイナリがビルドされます。

   ```vim
   let g:goda_anymotion#engine = 'goda:kasane'
   ```

kasane の設定は
[kasane の Go バインディングの README](https://github.com/gw31415/kasane/tree/main/go)
にあります。ローマ字表もここで `RomajiRules` に書きます。表を JSON などの
別ファイルに置き、`main.go` が起動時に読むようにすれば、表を変えてもビルドし直さずに
済みます。Vim script から一時的に変えたいときだけ `g:goda_anymotion#engine_params` に
`#{romaji: {'ca': 'か'}}` のように渡せます (`RomajiRules` の後に足されます)。

</details>

## Documentation

[`:help goda_anymotion`](doc/goda_anymotion.txt): the options, the engines
and their params, the highlights.

The tests: `go test ./...` (`./test` runs Vim and Neovim, the ones installed,
in a pseudo terminal; `engines/kasane` needs cgo).

## Inspiration

[fuzzy-motion.vim](https://github.com/yuki-yano/fuzzy-motion.vim) by yuki-yano,
which this plugin started as a replacement for on goda.vim.

## License

MIT
