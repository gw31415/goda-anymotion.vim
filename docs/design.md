# goda-anymotion.vim 設計

状態: 改訂 2 (2026-12-01)。API を Vim のやり方に沿って作り直し、実装も
これに合わせた (commit abdea01)。変更点は 11 章にまとめた。

fuzzy-motion.vim の代わりになるプラグイン。画面に見えている任意の位置へ
飛ぶ。小文字で絞り込み、大文字のラベルで移動する操作は fuzzy-motion.vim と
同じ。照合エンジンは差し替えられる。

## 1. 目標と範囲

MVP に入れるもの:

- 通常モードからのジャンプ 1 つ。対象は見えているウィンドウ (分割を含む)
- 小文字・数字・記号でクエリを打って絞り、大文字のラベルで移動する
- エンジンの差し替え。エンジンは関数 (既定は `matchfuzzypos()`) か、
  goda のバイナリに組み込んだもの (kasane/go など) のどちらか
- Vim と Neovim の両対応

MVP に入れないもの:

- オペレータ待ちモードとビジュアルモード (モーションとしての利用)。
  flash.nvim のリモートアクションや検索との統合、leap の 2 文字ジャンプの
  ような別モードも入れない。オペレータ待ちとビジュアルの扱いは 10.3 で
  方針だけ決める

決定済みの方針:

- Ex コマンド、`<Plug>` マッピング、`plugin/` スクリプト、既定のキー
  マップは置かない。入口は autoload 関数だけ
- `setup()` は置かない。設定はグローバル変数で持つ
- goda.vim を前提にする。goda が使えない場合への代替は考えない
- 候補が 1 つになっても自動では飛ばない。ラベル用の前置キーは置かない
- ラベルは常に 1 文字。ラベルより候補が多ければ、上位の候補だけに絞る
- エンジンの形は `matchfuzzypos()` そのもの。位置は文字インデックスで返す

## 2. 前提として確認したこと

- goda.vim は、プラグインを Go プログラムとして 1 つのバイナリに
  ビルドする。エディタはそのバイナリを子プロセスとして起動し、標準
  入出力で話す。Neovim は msgpack-rpc、Vim は JSON チャネルを使う。拡張は
  実行時に読み込まない。利用者の設定モジュール (`main.go`) が import して、
  ビルドの時点で固定する。
- `goda#configured#new()` は、利用者の設定モジュールからバイナリを
  ビルドして起動する流れをまとめたもの。goda-cmp.vim と同じ形で、
  `g:goda_anymotion#config_dir`、`g:goda_anymotion#binary`、
  `goda_anymotion#build()` を使う。
- kasane/go (kasane の Go バインディング) は kasane を cgo で静的リンクした Go パッケージ。一致位置は
  バイト範囲で返す。対応は linux/amd64、linux/arm64、darwin/arm64。
- `matchfuzzypos()` は Vim 8.2.1665 以降と Neovim の両方にある。一致位置は
  文字インデックスで返す。クエリの空白は語の区切りとして扱い、各語を
  順不同で照合する。
- goda エンジンでも通信はゼロにならない。kasane は同じバイナリに
  リンクされるが、エディタとバイナリの間ではキー入力ごとに 1 往復の
  RPC が起きる。そのため候補のテキストはジャンプの開始時に 1 回だけ送る。

## 3. 全体構成

```
┌──────────── Vim / Neovim ────────────────────────────┐
│ goda_anymotion#jump([{opts}])                        │
│   1. 対象ウィンドウと候補 (項目) を集める            │
│   2. getcharstr() でキーを読む                       │
│        小文字など → クエリ更新 → エンジンで照合      │
│        大文字     → そのラベルの位置へ移動           │
│   3. 一致箇所とラベルを描く                          │
│                                                      │
│ エンジン                                             │
│   ├ 関数 (Funcref / 関数名 / Lua 関数)               │
│   │   既定は function('matchfuzzypos')               │
│   └ 'goda:<name>'  goda#request() 経由               │
└────────────────────────────────┬─────────────────────┘
                                 │ goda (JSON / msgpack-rpc)
┌────────────────────────────────▼─────────────────────┐
│ 利用者の設定モジュールからビルドしたバイナリ          │
│   anymotion.Plugin(engines)  ← このリポジトリの Go   │
│     └ "<name>": 利用者が登録したエンジン             │
└──────────────────────────────────────────────────────┘
```

入力ループと描画は Vim script で書く。キーを読むことも画面に描くことも
エディタ側の仕事で、Go に移してもキーごとの往復が増えるだけだからだ。
関数エンジンはエディタの中で完結し、バイナリを起動しない。

## 4. 公開 API

### 4.1 関数

公開するのは次の 2 つだけ。

```vim
goda_anymotion#jump([{opts}])  " 移動したら 1、しなければ 0 を返す
goda_anymotion#build()         " goda エンジンのバイナリをビルドする (goda.vim の流儀)
```

キーへの割り当ては利用者が書く。`<Cmd>` を使う形だけをサポートする。
`:call ...<CR>` の形では、呼び出しがコマンドラインに表示されてしまう。

```vim
nnoremap s <Cmd>call goda_anymotion#jump()<CR>
```

`jump()` を呼ぶ `<Cmd>...<CR>` は、マッピングの最後に置くこと。
`getcharstr()` は先行入力を読むので、後ろに続くキー (`<CR>zz` の `zz` など)
はクエリとして読まれてしまう。`inputsave()` で先行入力を退避すると
マクロや `feedkeys()` での利用が壊れるので、退避はしない。

Neovim の Lua からは `vim.fn['goda_anymotion#jump']()` で呼ぶ。Lua 用の
ラッパーは置かない。

### 4.2 `{opts}` (呼び出しごとの引数)

| キー | 既定値 | 意味 |
|---|---|---|
| `winids` | 現在のタブページの通常ウィンドウ (5.1) | 対象にするウィンドウ ID の List |
| `engine` | `g:goda_anymotion#engine` | エンジン (6 章) |
| `labels` | `g:goda_anymotion#labels` | ラベル文字 |
| `unit` | 関数エンジンは `'word'`、goda エンジンは Go 側が決める | `'word'` か `'line'` (5.1) |

- 知らないキーがあれば例外を投げる。綴りの間違いを黙って無視しないため。
- `winids` に指定したウィンドウは、種類で除外しない。呼び出した人が
  選んだものだからだ。ただし、現在のタブページにないウィンドウが
  あれば例外を投げる (`win_id2tabwin()` で確かめる)。

### 4.3 グローバル変数

設定はこの 2 つだけ。どちらも既定値がある。

| 変数 | 既定値 |
|---|---|
| `g:goda_anymotion#engine` | `function('matchfuzzypos')` |
| `g:goda_anymotion#labels` | `'ASDFGHJKLQWERTYUIOPZXCVBNM'` |

- 名前を `g:goda_anymotion#...` の形にする理由は 2 つある。1 つ目は、
  goda.vim が決める `g:goda_anymotion#config_dir` と
  `g:goda_anymotion#binary` と同じ形にそろうこと。2 つ目は、Funcref を
  入れられること。`g:goda_anymotion_engine` のような名前は小文字で
  始まるので、Funcref を入れると E704 になる。
- プラグインはこれらに値を書かない。ジャンプのたびに
  `get(g:, 'goda_anymotion#labels', 既定値)` で読む。`unlet` すれば既定値に
  戻る。`get()` は autoload ファイルを読み込まないので、vimrc で値を
  入れても起動は遅くならない。
- 値の検査はジャンプのときに行う。設定した時点で検査する仕組みは
  Vim にない。
- `engine` に入れられるもの: Funcref、関数名の文字列 (`'operatorfunc'` と
  同じ扱い)、`'goda:<name>'`。Neovim の `vim.g` は Lua 関数を持てない
  ので、Lua 関数のエンジンは `jump()` の `engine` 引数で渡す。

```vim
let g:goda_anymotion#engine = 'goda:myengine'
let g:goda_anymotion#labels = 'ASDFGHJKL'
```

```lua
vim.g['goda_anymotion#engine'] = 'goda:myengine'
vim.keymap.set('n', 's', function()
  vim.fn['goda_anymotion#jump']({ engine = my_lua_engine })
end)
```

### 4.4 ハイライト

すべて `highlight default link` で定義する。定義はジャンプのたびに
行う (何度実行しても結果は同じで、安い)。こうすると `:colorscheme` の後も
定義が戻るので、`ColorScheme` の autocmd も augroup も要らない。

| グループ | 既定のリンク先 | 用途 |
|---|---|---|
| `GodaAnymotionBackdrop` | `Comment` | 対象ウィンドウを暗くする |
| `GodaAnymotionMatch` | `Search` | 一致した文字 |
| `GodaAnymotionLabel` | `IncSearch` | ラベル |

プロンプトは `Question` で表示し、専用のグループは作らない。

### 4.5 エラー

- 引数やグローバル変数が不正なときは、例外を投げる。
  例: `throw 'goda_anymotion: labels must be ...'`。
  スクリプトから捕まえられるようにするため。接頭辞は autoload の名前に
  そろえる。
- ジャンプ中にエンジンや goda が失敗したときは、例外を投げない。後始末を
  してから `[goda_anymotion] ...` を `ErrorMsg` で `echomsg` し、0 を返す。
  例: 未知の goda エンジン、バイナリがない、エンジンが不正な値を返した。
  マッピングから直接呼んだ関数が例外を投げると、E605 とスタックが
  表示されてしまうため。
- 後始末は手順ごとに独立させる。描画の消去に失敗しても、エンジン側の
  後始末は必ず行う。

### 4.6 置かないもの

- `setup()`、設定を読み出す関数、エンジンの登録関数
- Lua ラッパー
- `User` の autocmd イベント。`jump()` は同期的に動いて戻り値を返すので、
  呼んだ側がそのまま後の処理を書ける
- 内部の autoload 関数は `goda_anymotion#internal#...` の下に置く。
  ヘルプに載せるのは 4.1 の 2 つの関数と、4.3 の変数だけ

## 5. 動作の詳細

### 5.1 対象ウィンドウと候補

1. `winids` が無ければ、現在のタブページのウィンドウから次のものを除いた
   全部を対象にする。現在のウィンドウを先頭にする。
   - Neovim の floating window と、`focusable` でないもの
   - Vim の popup
   - 端末ジョブが実行中の terminal バッファ
2. コマンドラインウィンドウの中 (`getcmdwintype() !=# ''`) では、現在の
   ウィンドウだけを対象にする。そこから他のウィンドウへは `win_gotoid()`
   で移れない (E11)。
3. 対象ウィンドウは 1 回だけ数え、候補の収集にも描画にも同じリストを使う。
4. 各ウィンドウの `line('w0')` から `line('w$')` までを読む。閉じた
   折り畳みの中の行は飛ばす。
5. `unit` に応じて項目を作る。
   - `'word'`: 単語ごとに 1 項目。単語の切り出し方は fuzzy-motion と同じ
     考え方で、英数字の並びと、非 ASCII 文字の並びを単語とする。
     `matchfuzzypos()` を行全体に当てると、離れた文字を拾ってしまうので
     既定はこちら。切り出しのパターンは内部の定数で、MVP では設定にしない。
     設定にするなら `'iskeyword'` と同じくバッファごとの値であるべきなので、
     必要になったときに改めて考える。
   - `'line'`: 1 行 1 項目。一致範囲を正しく返すエンジン
     向け。一致した文字の並びの先頭が、それぞれジャンプ先になる。
6. 項目は `#{text, ...}` の辞書。エンジンが読むのは `text` だけ。

### 5.2 入力ループ

`getcharstr()` で 1 文字ずつ読む。

| 入力 | 動作 |
|---|---|
| 小文字・数字・記号・空白 | クエリに足して照合し直す |
| 表示中のラベルの大文字 | その位置へ移動して終わる |
| 表示されていない大文字 | 無視する (ベルは鳴らさない) |
| `<BS>` / `<C-h>` | クエリを 1 文字消す |
| `<C-w>` / `<C-u>` | クエリを空にする |
| `<CR>` | 先頭 (最もよい) 候補へ移動する |
| `<Esc>` / `<C-c>` | 取り消す |
| その他の特殊キーと制御文字 | 無視する |

- 照合は大文字小文字を区別しない。クエリに大文字は入らない。
- 照合はクエリが 1 文字以上のときに行う。
- `<C-c>` の割り込みも含め、どの終わり方でも描画を消し、プロンプトを
  片付ける。
- `'langmap'`、`'keymap'`、IME はループの中では効かない。日本語は
  ローマ字で打ち、エンジンに読ませる前提にする。

### 5.3 並べ方とラベル

- 候補はエンジンのスコア順に並べる。同点なら、カーソルからの画面上の
  距離が近い順にする (現在のウィンドウを優先)。
- 上位からラベルの数だけを残し、それぞれに 1 文字のラベルを付ける。
  残りは表示しない。クエリを打ち足せば、隠れていた候補が上位に入る。
- クエリが伸びても、残っている候補のラベルは変えない (flash.nvim と同じ)。
  見ている途中でラベルが入れ替わると押し間違えるため。

### 5.4 描画

- 暗くする背景と一致箇所は、`matchadd()` と `matchaddpos()` の
  `{window}` 指定で描く。ウィンドウごとに描けて、Vim と Neovim で同じ
  コードになる。
- ラベル
  - Neovim では overlay の extmark で描く。同じバッファが 2 つの
    ウィンドウに表示されていると、extmark は両方に出てしまう。そこで、
    ウィンドウごとの名前空間を `nvim__ns_set()` でそのウィンドウに
    限定する。`nvim__` で始まる非公開 (実験的) API なので、これがない
    バージョンでは描画せずにエラーにする。要求バージョンは 7 章。
  - Vim には文字に重ねる仮想テキストがないので、`screenpos()` の位置に
    小さな popup を置く。popup は使い回す。
- 幅 2 の文字の上に 1 文字のラベルを重ねるときは、空白を足して幅を
  合わせる。

### 5.5 画面に見えない位置

- 閉じた折り畳みの中は候補にしない。
- `'nowrap'` で横にスクロールして画面の外に出た位置と、`'display'` の
  `lastline` で省略された末尾は、`screenpos()` が 0 を返すので除く。
- `conceallevel` が 0 でないウィンドウでは、隠れた文字にあるジャンプ先を
  `synconcealed()` で除く。Treesitter による conceal は後回し。
- 位置の単位: エンジンの一致位置は文字インデックス。コアは描画と
  ジャンプの直前に `byteidx()` でバイト位置に直す。

### 5.6 移動と jumplist

1. `win_gotoid()` で移り、その結果を確かめる。ジャンプの途中で
   タイマーなどが対象のウィンドウを閉じていたら、エラーにして移動しない。
2. 移った先のウィンドウで、位置が今と違えば `normal! m'` を実行する。
   `/`、`G`、`%` と同じく常に jumplist に積み、無効にする設定は設けない。
   なお `keepjumps call goda_anymotion#jump()` は効かない。`:keepjumps` は
   呼ばれた関数の中と `win_execute()` には及ばないことを確かめた。
3. `cursor()` で動く。
4. 戻り方: 同じウィンドウの中なら `''` か `<C-o>`。別のウィンドウへ
   移ったなら `<C-w>p` で元のウィンドウに戻る。移った先の `<C-o>` では、
   そのウィンドウのジャンプ前の位置に戻る。

## 6. エンジン

### 6.1 関数エンジン

エンジンは `matchfuzzypos()` と全く同じ形の関数。

```
Engine(items, query, #{key: 'text'}) -> [matched, positions, scores]
```

| 名前 | 中身 |
|---|---|
| `items` | `text` を持つ辞書の List |
| `query` | 小文字のクエリ |
| 第 3 引数 | 常に `#{key: 'text'}`。それ以外のキーは入れない |
| `matched` | 一致した `items` の要素。同じ辞書をそのまま返す |
| `positions` | 各要素の `text` の中で一致した位置。0 始まりの文字インデックス |
| `scores` | 大きいほどよい |

- 3 つの List は同じ長さで、同じ順番に並ぶ。並び順そのものは問わない。
  コアが並べ直す。
- 第 3 引数に自分の情報を混ぜると、`matchfuzzypos()` が将来その名前の
  キーを読み始めたときに動きが変わる。また Lua の関数に Funcref を含む
  辞書を渡すことにもなる。だから `#{key: 'text'}` だけを渡す。
- 既定値は `function('matchfuzzypos')`。変換なしでそのまま使える。
- `engine` の値が関数名の文字列なら、`function()` で Funcref にする。
- エンジンの登録の仕組みは作らない。関数は変数に入れておけば足りる。

### 6.2 goda エンジン: `'goda:<name>'`

利用者の設定モジュール (goda-cmp.vim と同じ形):

```go
package main

import (
	"github.com/Shougo/goda.vim/host"

	"github.com/gw31415/goda-anymotion.vim/anymotion"
)

func main() {
	host.Main(anymotion.Plugin(map[string]anymotion.Engine{
		// "myengine": myengine.New(...),
	}))
}
```

エンジンの設定は `main.go` だけに書く。Vim 側からエンジンへ設定を渡す
道 (改訂 1 の `engine_opts`) は作らない。設定する場所が 2 つになるからだ。

**Go の型**

```go
type Item struct {
	Index int
	Text  string
}

// Match は matchfuzzypos() の結果の 1 要素に当たる。
type Match struct {
	Index     int     // Item.Index
	Positions []int   // Text の中の 0 始まりの文字 (rune) インデックス
	Score     float64 // 大きいほどよい
}

type Engine interface {
	Unit() string // "word" か "line"。そのエンジンの既定の unit
	Begin(ctx context.Context, items []Item, unit string) (Session, error)
}

type Session interface {
	Match(ctx context.Context, query string) ([]Match, error)
	Close() error
}

func Plugin(engines map[string]Engine) sdk.Plugin // goda.vim のプラグイン "anymotion"
```

**リクエスト** (プラグイン `anymotion`)

| メソッド | 引数 | 戻り値 | 呼ぶとき |
|---|---|---|---|
| `unit` | engine | `'word'` か `'line'` | エンジンごとに 1 回。結果はキャッシュする |
| `begin` | engine, texts, unit | なし | ジャンプごとに 1 回 |
| `match` | engine, query | `[indexes, positions, scores]` | キー入力ごと |

- ジャンプは入力ループの間ずっと画面を占有するので、同時に 1 つしか
  起きない。そのためセッション ID は使わない。
- `begin` は、そのエンジンの前のセッションを閉じてから新しく始める。
  明示的な `end` は置かない。後始末は次の `begin` か、プラグインの
  `Close` (バイナリの終了時) が行う。改訂 1 の `end` は通知だったので、
  失敗したり届かなかったりすると、セッションが残り続けた。
- `match` の戻り値は `matchfuzzypos()` の形に合わせて 3 つの List にする。
  `indexes` は `begin` で送ったテキストの番号。Vim 側で `items` の辞書に
  引き直す。
- 改訂 1 の `status` は Vim 側から呼んでいなかったので削った。
  `goda#configured#new()` には `status: v:false` を渡す。
- 位置の変換はアダプタの責任。バイト範囲を返すエンジンは
  `anymotion.RunePositions()` で文字インデックスの列に直す。
- エンジンは `engines/<name>` に、本体と同じ Go モジュールのパッケージとして
  置く (改訂 3)。`anymotion` パッケージはどのエンジンも知らず、純 Go のまま。
  同じモジュールなので、goda の workspace が拾うインストール済みの本体と
  エンジンの版が必ず揃う (別モジュールにすると、入れ子のモジュールは
  workspace に拾われず、go.mod の固定版と組まれて版ずれが起きる)。cgo の
  エンジンも、import しない利用者にはビルドされない。

**goda エンジンの注意**

- 初回の自動ビルドは cgo を含むので時間がかかる。README では、
  `hook_post_update` で `goda_anymotion#build()` を呼ぶ設定を勧める。
- バイナリがない、起動に失敗した、タイムアウトした、のいずれでも、
  4.5 のとおりエラーを表示して中止する。

## 7. Vim / Neovim の差と要求バージョン

| 項目 | Vim | Neovim |
|---|---|---|
| 最低バージョン | 9.1 (goda.vim と同じ)、`+popupwin` と `+textprop` | 0.11 (goda.vim と同じ)。`nvim__ns_set()` が必要 |
| ラベル | popup (使い回す) | overlay の extmark |
| 背景と一致箇所 | `matchadd()` / `matchaddpos()` | 同左 |
| 除外するウィンドウ | popup | floating window |
| goda との通信 | JSON チャネル | msgpack-rpc |

`has('nvim')` の分岐は、ラベルの描画とウィンドウの除外だけに閉じ込める。

## 8. リポジトリ構成

```
autoload/goda_anymotion.vim                jump(), build()
autoload/goda_anymotion/internal/*.vim     内部 (候補, ラベル, 描画, エンジン, goda)
doc/goda_anymotion.txt                     ヘルプ (関数・変数・ハイライトにタグ)
go.mod                                     module github.com/gw31415/goda-anymotion.vim
anymotion/                                 Go: Engine, Session, Plugin
engines/<name>/                            Go: 本体と同じモジュールのエンジン (例 engines/kasane, cgo)
config/                                    設定モジュールのひな形 (別モジュール、エンジン未登録)
test/                                      Vim と Neovim の e2e
test/goda/                                 テスト用のバイナリ (純 Go のエンジン goda:substr)
docs/design.md                             この文書
```

`plugin/` と `lua/` は置かない。

## 9. テスト

- Vim script 部分は、Vim と Neovim を擬似端末で起動し、`feedkeys()` で
  キーを送ってカーソル位置を確かめる。分割ウィンドウ、全角文字、
  折り畳み、`<Esc>`、`<BS>`、jumplist、ラベルの維持を扱う。
  改訂 2 の実装で、Vim 9.1 と Neovim 0.12 の両方で 17 件 (goda:kasane の
  2 件を含む) が通った。改訂 1 のテストは関数の一覧の取り方を誤っていて、
  1 件も実行されていなかった。
- Go の `anymotion` パッケージは、ハンドラを直接呼んで単体テストする。
- goda エンジンの e2e: `test/goda` のバイナリ (純 Go のエンジン
  `goda:substr`) をビルドし、`g:goda_anymotion#binary` で指して確かめる
  (改訂 3。それまでは kasane のアダプタで確かめていた)。
- ヘルプは `:helptags` が通ることを確かめる。

## 10. 決定事項と未決事項

### 10.1 決定済み

1. Ex コマンド・`<Plug>`・`plugin/` を置かない。入口は autoload 関数だけ。
2. 自動ジャンプしない。ラベルの前置キーを置かない。
3. ラベルは 1 文字だけ。足りなければ上位の候補に絞る。
4. エンジンは `matchfuzzypos()` と同じ形にする。位置は文字単位で、
   変換はアダプタで行う。
5. エンジンは関数と goda の 2 種類。既定は `function('matchfuzzypos')`。
6. goda.vim を前提にする。代替は用意しない。
7. 対象ウィンドウはウィンドウ ID の List (`winids`) で指定する。
8. `setup()` を置かない。設定は `g:goda_anymotion#engine` と
   `g:goda_anymotion#labels` の 2 つで、どちらも既定値がある。

### 10.2 未決 (実装しながら決める)

1. プロンプトをコマンドラインに出すか、カーソル付近に浮かべるか。
   Neovim の `cmdheight=0` ではコマンドラインが見えない。
2. 巨大な画面での性能。縦長のモニタで多数分割した場合の候補数と、
   goda の `begin` で送る量。1 キーあたり 16 ms 以内を目安に測る。
3. conceal を照合のテキストからも除くか (5.5)。

### 10.3 オペレータ待ちとビジュアル (MVP の外)

`<Cmd>` のマッピングから呼べば、ビジュアルモードでは選択範囲が伸び、
オペレータ待ちモードでは文字単位で排他的なモーションになる。これは
Vim の標準の仕組みでそうなるので、特別な実装は要らない。ただし、
ウィンドウを越える移動はどちらのモードとも組み合わせられない。

MVP では `nnoremap` だけをサポートする。対応するときは次のようにする。

- 通常モード以外では `winids` の既定を `[win_getid()]` にする。
- 他のウィンドウを指定されたら例外を投げる。
- `.` で繰り返すとクエリを聞き直すこと、`v:count` は使わないことを
  ヘルプに書く。

## 11. 改訂 2 で変えた点 (敵対的レビューの結果)

| 改訂 1 | 改訂 2 | 理由 |
|---|---|---|
| `windows: 'visible' \| 'current'` | `winids` (ウィンドウ ID の List) | 利用者の指摘。ID のほうが一般的で、組み合わせられる |
| `goda_anymotion#setup()` | `g:goda_anymotion#engine` / `#labels` | 利用者の指摘。Vim の設定はグローバル変数で持つ |
| 9 個のオプション | 変数 2 つと引数 4 つ | `min_query`、`sort`、`prompt`、`jumplist`、`engine_opts`、`word_patterns` は設定である必要がなかった |
| `jumplist` オプション | 常に `m'` を打つ | `/`、`G` と同じ扱いにした。`:keepjumps` は効かない |
| 第 3 引数 `ctx` (`key` に加えて独自のキー) | `#{key: 'text'}` だけ | `matchfuzzypos()` と文字どおり同じ形にした |
| エンジン辞書、`engine#register()`、名前での解決 | Funcref、関数名、`'goda:<name>'` | 「関数か goda か」という決定に合わせた |
| goda エンジンの unit を Vim 側で固定 | Go の `Engine.Unit()` と `unit` リクエスト | unit はエンジン自身の性質なので |
| セッション ID、`end` 通知、`status` | `begin` / `match` / `unit`、セッション ID なし | ジャンプは同時に 1 つ。通知は失敗するとセッションが残る。`status` は呼ばれていなかった |
| 何でも例外を投げる | 引数の誤りは例外。実行中の失敗は ErrorMsg を出して 0 を返す | マッピングから呼ぶと E605 とスタックが出るので |
| Lua ラッパー | なし | `vim.fn` で足りる。API が 2 つになるのを避けた |
| `ColorScheme` の autocmd | ジャンプのたびに `default link` | autocmd がなくても毎回定義し直せば済む |
| `GodaAnymotionPrompt` | `Question` を直接使う | `prompt` オプションと一緒に削った |
| `User GodaAnymotionJumpPost` | なし | `jump()` は同期的で戻り値を返す |
| 内部関数が公開の名前空間にある | `goda_anymotion#internal#...` | ヘルプに載るものだけを公開とする |
| ベルを鳴らす (設計) / 何もしない (実装) | 鳴らさない | 設計と実装の食い違いをなくした |
| `nvim__ns_set()` がなければ黙って続ける | なければエラーにする | ラベルが別のウィンドウにも出るのを防ぐため |

レビューで挙がったが採らなかったもの:

- オペレータ待ちとビジュアルへの対応を今すぐ入れる案。利用者が MVP の
  範囲外としたので、方針だけを 10.3 に書いた。
