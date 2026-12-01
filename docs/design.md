# goda-anymotion.vim 設計

状態: 確定 (2026-12-01)。10 章の未決事項のうち 17〜19 は決定済み。

fuzzy-motion.vim の代わりになる、画面に見えている任意の位置へ飛ぶプラグイン。
小文字で絞り込み、大文字のラベルで移動する操作は fuzzy-motion.vim と同じにし、
API は leap.nvim と flash.nvim に寄せる。照合エンジンは差し替えられる。

## 1. 目標と範囲

MVP に入れるもの:

- 見えているすべてのウィンドウ(分割を含む)を対象にした 1 つのジャンプ
- 小文字(と数字・記号)でクエリを入力して絞り込み、大文字のラベルで移動
- エンジンの差し替え。既定は Vim 組み込みの `matchfuzzypos()`
  (依頼文の「fuzzymatchpos」はこの関数のこととして扱う)。goda のプラグイン
  バイナリに組み込んだエンジン(goda-kasane)も使える
- Vim と Neovim の両対応
- 既定のキーマップも Ex コマンドも置かない。入口は autoload 関数だけ

MVP に入れないもの(後で足せるように API の形だけ考えておく):

- オペレータ待ちモードとビジュアルモード(`d{motion}` などのモーション)
- flash.nvim のリモートアクション、検索 (`/`) との統合、Treesitter
- leap の 2 文字ジャンプのような別モード
- Telescope 等との連携

## 2. 前提として確認したこと

- goda.vim はプラグインを Go プログラムとして 1 つのバイナリにビルドし、
  エディタはそのバイナリを子プロセスとして起動して標準入出力で話す
  (Neovim は msgpack-rpc、Vim は JSON チャネル)。拡張は実行時に読み込まず、
  利用者の設定モジュール (`main.go`) が import してビルド時に固定する。
- `goda#configured#new()` が「利用者の設定モジュールからバイナリをビルドし、
  無ければ/古ければ自動でビルドして起動する」流れをまとめて提供している
  (goda-cmp.vim と同じ形)。
- goda-kasane は kasane を cgo で静的リンクした Go パッケージ。
  `Source.Replace` / `Upsert` で項目を入れ、`Engine.Search` でクエリごとの
  結果(ハイライト範囲はバイトオフセット)を得る。対応は linux/amd64,
  linux/arm64, darwin/arm64。Migemo 辞書は同梱していない。
- `matchfuzzypos()` は Vim 8.2.1665 以降と Neovim の両方にあり、一致位置を
  **文字インデックス**で返す(バイトではない)。

ここから分かる重要な点が 1 つある。goda 経由のエンジンも「通信なし」ではない。
kasane はバイナリに直接リンクされるので kasane 用の別プロセスや stdio
サーバーは要らないが、Vim/Neovim と goda バイナリの間ではキー入力ごとに
1 往復の RPC が起きる。設計ではこの往復を 1 キー 1 回に抑え、候補の送信は
ジャンプ開始時の 1 回だけにする(5 章)。

## 3. 全体構成

```
┌──────────── Vim / Neovim ────────────────────────────┐
│ goda_anymotion#jump(opts)                            │
│   1. collect   見えているウィンドウから候補を集める  │
│   2. loop      getcharstr() でキーを読む             │
│        小文字 → クエリ更新 → engine.match()          │
│        大文字 → ラベル選択 → jump                    │
│   3. render    ラベルと一致箇所を描く                │
│   4. jump      win_gotoid() + cursor()               │
│                                                      │
│ エンジン層 (共通インターフェース)                     │
│   ├ Funcref / Lua 関数      既定は matchfuzzypos     │
│   └ goda:<name>             goda#request() 経由      │
└────────────────────────────────┬─────────────────────┘
                                 │ goda (JSON / msgpack-rpc)
┌────────────────────────────────▼─────────────────────┐
│ 利用者の設定モジュールからビルドしたバイナリ          │
│   anymotion.Plugin(engines)  ← このリポジトリの Go   │
│     └ "kasane": goda-kasane (cgo, 静的リンク)        │
└──────────────────────────────────────────────────────┘
```

方針:

- **goda.vim を前提にする(決定)。** goda.vim は必須の依存で、goda が
  使えない場合(未インストール、未ビルド、非対応 OS)への代替は用意しない。
- **入力ループと描画は Vim script で書く。** キーを読むことと画面に描くことは
  どちらにしてもエディタ側の仕事で、Go に置くとキーごとの往復が増えるだけ
  なので。既定の `matchfuzzypos()` もエディタ内で完結し、バイナリを起動しない。
- 描画だけはエディタごとに分ける(Neovim は extmark、Vim は popup)。
- Neovim 向けに Lua の薄いラッパーを置き、Lua 関数をエンジンとして渡せる
  ようにする。

## 4. 公開 API

名前は goda のエコシステムに合わせて `goda_anymotion` を接頭辞にする
(`goda#configured#new('anymotion')` が `goda_anymotion#build()` などを
前提にしているため)。

### 4.1 Vim script

```vim
" 既定値の設定(何度呼んでもよい。後の呼び出しが上書き)
call goda_anymotion#setup(#{
      \ engine: function('matchfuzzypos'),
      \ labels: 'ASDFGHJKLQWERTYUIOPZXCVBNM',
      \ })

" ジャンプ。opts は setup() の値をこの呼び出しだけ上書きする
call goda_anymotion#jump()
call goda_anymotion#jump(#{windows: 'current'})

" エンジンの登録
call goda_anymotion#engine#register('mine', #{
      \ match: function('s:match'),
      \ unit: 'word',
      \ })
```

キーへの割り当ては利用者が書く:

```vim
nnoremap s <Cmd>call goda_anymotion#jump()<CR>
```

**Ex コマンド、`<Plug>` マッピング、`plugin/` スクリプトは置かない(決定)。**
すべて autoload に置き、最初の呼び出しで読み込む。ハイライトの既定値
(`default link`)も最初の呼び出しで定義し、同時に `ColorScheme` の autocmd を
登録する。

### 4.2 Lua (Neovim)

```lua
require('goda_anymotion').setup({ engine = 'goda:kasane' })
vim.keymap.set('n', 's', function() require('goda_anymotion').jump() end)

-- Lua 関数をエンジンにする
require('goda_anymotion').jump({
  engine = function(items, query, ctx) ... end,
})
```

Lua 側は opts を Vim script の `goda_anymotion#jump()` に渡すだけ。Lua 関数の
エンジンは Lua 側の表に登録し、Vim script からは `v:lua` 経由で呼ぶ。

### 4.3 オプション

| キー | 既定値 | 意味 |
|---|---|---|
| `engine` | `function('matchfuzzypos')` | Funcref、Lua 関数、エンジン辞書、登録名、`'goda:<name>'` |
| `windows` | `'visible'` | `'visible'`: 現在のタブページの通常ウィンドウ全部。`'current'`: 現在のウィンドウのみ |
| `labels` | `'ASDFGHJKLQWERTYUIOPZXCVBNM'` | ラベル文字。大文字のみ許す(5.4) |
| `unit` | エンジンの既定 | `'word'` か `'line'`(5.1) |
| `word_patterns` | fuzzy-motion と同等 | `unit: 'word'` のときの単語の正規表現(Vim 正規表現) |
| `min_query` | `1` | これより短いクエリではラベルを出さない |
| `sort` | `'score'` | ラベル順。`'score'` か `'distance'`(カーソルからの距離) |
| `jumplist` | `v:true` | 移動前に jumplist に積む |
| `prompt` | `'anymotion> '` | コマンドラインに出すプロンプト |

## 5. 動作の詳細

### 5.1 候補の収集 (collect)

1. 対象ウィンドウを列挙する。`'visible'` なら `gettabinfo()` のウィンドウの
   うち、Neovim の floating window (`nvim_win_get_config().relative != ''`)
   と Vim の popup を除く。`focusable` でないもの、`'buftype'` が
   `terminal` で端末ジョブ実行中のものも除く。
2. 各ウィンドウの `line('w0')` から `line('w$')` を `getbufline()` で読む。
   閉じた折り畳み (`foldclosed()`) の中の行は飛ばす(5.6)。
3. `unit` に応じて項目 (item) を作る。
   - `word`: `word_patterns` の各パターンで `matchstrpos()` を回し、
     単語ごとに 1 項目。fuzzy-motion と同じ考え方。`matchfuzzypos()` は
     行全体に当てると離れた文字を拾ってしまうので既定はこちら。
   - `line`: 1 行 1 項目。kasane のように一致範囲を正しく返すエンジン向け。
     一致範囲の先頭がジャンプ先になる。
4. 項目は `{text, winid, lnum, col}` を持つ (col は 1 始まりのバイト位置)。
   エンジンには `text` の一覧と通し番号だけを渡す。

`'nowrap'` で横にスクロールしているウィンドウでは、画面外の列にある候補を
除く (`winsaveview().leftcol` と表示幅で判定)。

### 5.2 入力ループ

`getcharstr()` で 1 文字ずつ読む。

| 入力 | 動作 |
|---|---|
| 小文字・数字・記号・空白 | クエリに追加して再照合 |
| ラベルの大文字 | その候補へ移動 |
| ラベルにない大文字 | 無視(ベルを鳴らす) |
| `<BS>` / `<C-h>` | クエリを 1 文字戻す |
| `<C-w>` | クエリを空にする |
| `<CR>` | 先頭(最もよい)候補へ移動 |
| `<Esc>` / `<C-c>` / `<C-[>` | 取り消し |

ループ全体を `try ... finally` で包み、例外(`<C-c>` による Interrupt を
含む)でも必ず描画を消してプロンプトを片付ける。

### 5.3 ラベル付け

- ラベルの順番は `sort` に従う。`'score'` ではエンジンのスコア順、同点なら
  カーソルからの距離(現在のウィンドウ優先、次に画面上の距離)。
- **クエリが伸びてもラベルを付け替えない。** 前回と同じ候補がまだ残って
  いれば同じラベルを保つ(flash.nvim の挙動)。見ている途中でラベルが
  入れ替わると押し間違いが起きるため。
- **ラベルは常に 1 文字。** 候補がラベル数を超えたら、並び順の上位から
  ラベル数までに絞り、残りは表示しない(決定)。クエリを打ち足して
  絞り込めば、隠れていた候補が上位に入ってくる。2 文字ラベルは使わない。

### 5.4 大文字とクエリの衝突

この操作体系の要は「クエリは小文字、選択は大文字」で入力の役割が分かれて
いることにある。flash.nvim のように「次に打たれそうな文字をラベルから
除く」処理が要らない。その代わりに次の制約がある。

- クエリに大文字を入れられない。照合は常に大文字小文字を区別しない
  (smartcase は使えない)。`matchfuzzypos()` は元々区別しない。
  kasane には小文字化したクエリを渡す。
- `labels` に小文字や数字を入れることは禁止する(setup 時にエラー)。
- ラベル用の前置キーは用意しない(決定)。小文字で絞り大文字で選ぶ設計
  そのものが役割の切り替えなので、前置キーは要らない。
- 候補が 1 つになっても自動では移動しない(決定)。打ち続けた文字が
  通常モードのコマンドとして漏れる事故を避けるため。`<CR>` か
  ラベルで移動する。

### 5.5 描画

ハイライトグループ(すべて `default link` で定義し、`ColorScheme` で
定義し直す):

| グループ | 既定のリンク先 | 用途 |
|---|---|---|
| `GodaAnymotionBackdrop` | `Comment` | 対象範囲を暗くする |
| `GodaAnymotionMatch` | `Search` | 一致した文字 |
| `GodaAnymotionLabel` | `IncSearch` 相当 | 1 文字目のラベル |
| `GodaAnymotionPrompt` | `Question` | プロンプト |

- **Neovim**: 名前空間を 1 つ作り、ラベルは `virt_text_pos = 'overlay'` の
  extmark、一致箇所とバックドロップは `hl_group` の extmark で描く。
  閉じるときは `nvim_buf_clear_namespace()`。
- **Vim**: 一致箇所とバックドロップは `prop_add()` のテキストプロパティ
  (または `matchaddpos()` をウィンドウごと)。ラベルは文字に重ねる手段が
  テキストプロパティに無いので、`screenpos()` で画面位置を求めて小さな
  `popup_create()` を置く。ラベル数だけ popup を作るので、popup は使い回す
  プールにする。
- 描画は 1 キーごとに差分で更新し、最後に 1 回だけ `redraw` する。

### 5.6 マルチバイト・表示幅・折り畳み・conceal

- **位置の単位は `matchfuzzypos()` に合わせる(決定)。** エンジンが返す
  一致位置は項目テキスト内の 0 始まりの**文字インデックス**。kasane の
  ようにバイトで返すエンジンは、ラップする側(kasane アダプタ)で文字
  インデックスに直す。コアは描画とジャンプの直前に `byteidx()` で
  バッファのバイト列に直す。
- **全角文字にラベルを重ねる。** 幅 2 の文字の上に 1 文字のラベルを
  overlay すると半分だけ残るので、ラベルの後ろに空白を足して幅を合わせる
  (`strdisplaywidth()` で判定)。タブも同様に表示幅で扱う。
- **wrap された行**: Vim の popup 位置は `screenpos()` が折り返しを考慮して
  くれる。画面に出ていない部分 (`'display'` の `lastline` で省略された
  末尾など) は `screenpos()` が 0 を返すので候補から除く。
- **折り畳み**: 閉じた折り畳みの中は見えないので候補にしない。折り畳みの
  先頭行(表示されている要約行)を対象にするかは、要約テキストが実際の
  行と違うので MVP では対象外。
- **conceal**: `conceallevel` で隠された文字も照合の対象になってしまい、
  ラベル位置もずれる。MVP では隠れた文字にあるジャンプ先を `synconcealed()`
  で弾くだけにし(Treesitter の conceal は Neovim の extmark を調べる必要が
  あるので後回し)、照合テキストからは除かない。Markdown のリンクなどで
  違和感が出るかは試して決める。
- **仮想テキスト**(inlay hint 等): Neovim の overlay extmark はバイト位置に
  付くので影響しない。Vim の `screenpos()` が仮想テキストを考慮するかは
  実装時に確かめる。

### 5.7 移動 (jump)

1. `jumplist` が真なら、移動先のウィンドウで `normal! m'` を実行してから
   動く(jumplist はウィンドウごとなので、移動先で `<C-o>` を押すと元の
   位置に戻れる)。元のウィンドウには `<C-w>p` で戻れる。
2. `win_gotoid(winid)` → `cursor(lnum, col)`。
3. 移動先が閉じた折り畳みに入らないことは 5.6 で保証済み。`'scrolloff'` で
   画面が動くことはあるが、元々見えていた位置なので許容する。
4. `User GodaAnymotionJumpPost` の autocmd を発火する(後の拡張点)。

ウィンドウを越える移動は通常モードでしか成り立たない。オペレータ待ちや
ビジュアルモードを足すときは `windows: 'current'` に強制する。

## 6. エンジンインターフェース

### 6.1 共通の形: `matchfuzzypos()` と同じ(決定)

エンジンの `match` は `matchfuzzypos({list}, {str}, #{key: 'text'})` と
同じ引数と戻り値を持つ。

```
match(items, query, ctx) -> [matched, positions, scores]

items     : list<dict>         各要素は少なくとも {text: string} を持つ (5.1)
query     : string             小文字化済みのクエリ
ctx       : dict               {unit, session, opts}
matched   : list<dict>         一致した items の要素 (同じ辞書をそのまま返す)
positions : list<list<number>> 各 matched の一致位置。text 内の 0 始まりの
                               文字インデックス
scores    : list<number>       大きいほどよい
```

- 3 つのリストは同じ長さで同じ順番。順番そのものは問わない(コアが
  `scores` で並べ直す)。
- `matched` の要素は `items` の辞書そのもの(コピーしない)。コアは辞書に
  入れておいた `idx` で元の候補を引く。
- `unit: 'word'` ではジャンプ先は項目の先頭で、`positions` はハイライト
  だけに使う。`unit: 'line'` では `positions` の**連続した文字の並びの
  先頭それぞれ**がジャンプ先になる。
- エンジン辞書は次のキーを持つ。`match` 以外は省略できる。

```vim
#{
  \ match: Funcref(items, query, ctx) -> [matched, positions, scores],
  \ begin: Funcref(items, ctx) -> any,   " 候補が決まった時に 1 回
  \ end:   Funcref(ctx),                 " ジャンプ終了時に 1 回
  \ unit:  'word',                       " 既定の unit
  \ }
```

`begin` が値を返したら `ctx.session` に入れて以後の `match` に渡す。
goda エンジンはこれでセッション ID を受け渡す。

### 6.2 既定: `function('matchfuzzypos')`

エンジンの種類は「関数」と「goda」の 2 つだけにする(決定)。組み込み
エンジンという種類は作らない。`matchfuzzypos()` は Vim の関数なので、
関数エンジンの既定値として `function('matchfuzzypos')` をそのまま使う。

そのためにコアは `ctx` に `key: 'text'` を入れて渡す。`matchfuzzypos()` は
第 3 引数の辞書の `key` を読み、知らないキー (`unit` など) は無視するので、
変換なしでエンジンになる。

### 6.3 Vim script / Lua 関数

利用者が書いた関数を `engine` に直接渡すか、
`goda_anymotion#engine#register()` で名前を付けて登録する。Funcref は
そのまま `match` とみなす。Lua 関数は Lua 側で表に登録し、
`v:lua.require'goda_anymotion.engine'.call(name, ...)` の形で呼ぶ。

用途の例: kensaku.vim (denops) を呼ぶ、`matchstrpos()` で正規表現を使う、など。

### 6.4 goda エンジン: `goda:<name>`

この形式だけ goda.vim が要る。

**Vim 側**

```vim
let s:goda = goda#configured#new('anymotion', #{
      \ version: 1, module: 'github.com/gw31415/goda-anymotion.vim'})
```

`goda:<name>` のエンジンは次の 3 つのリクエストを使う。

| メソッド | 引数 | 戻り値 | 呼ぶ時 |
|---|---|---|---|
| `begin` | engine 名, items, opts | session ID | 候補を集めた直後に 1 回 |
| `match` | session ID, query | matches | キー入力ごと |
| `end` | session ID | なし | 終了時(`goda#notify`) |

候補のテキストは `begin` で 1 回だけ送る。キーごとの往復はクエリと
結果だけになる。

**Go 側**(このリポジトリの Go パッケージ `anymotion`)

```go
package anymotion

type Item struct {
	Index int
	Text  string
}

// Match は matchfuzzypos() の 1 要素に当たる。
type Match struct {
	Index     int     // Item.Index
	Positions []int   // Text 内の 0 始まりの文字(rune)インデックス
	Score     float64 // 大きいほどよい
}

// Engine は 1 回のジャンプごとに Session を作る。
type Engine interface {
	Begin(ctx context.Context, items []Item, opts map[string]any) (Session, error)
}

type Session interface {
	Match(ctx context.Context, query string) ([]Match, error)
	Close() error
}

// Plugin は goda.vim のプラグイン "anymotion" を返す。
func Plugin(engines map[string]Engine) sdk.Plugin
```

**利用者の設定モジュール**(goda-cmp.vim と同じ形。`~/.vim/goda-anymotion/`
か `stdpath('config')/goda-anymotion/`)

```go
package main

import (
	"github.com/Shougo/goda.vim/host"
	"github.com/gw31415/goda-anymotion.vim/anymotion"
	"github.com/gw31415/goda-anymotion.vim/engine/kasane"
)

func main() {
	host.Main(anymotion.Plugin(map[string]anymotion.Engine{
		"kasane": kasane.New(kasane.Options{
			Dictionary: "/path/to/migemo-compact-dict",
		}),
	}))
}
```

```vim
call goda_anymotion#setup(#{engine: 'goda:kasane'})
```

**kasane アダプタ** (`engine/kasane`)

- `Begin`: 1 つの `kasane.Engine` を使い回し、セッションごとに
  `Source.Replace(ReplaceAtomic, items)` で中身を入れ替える
  (`Item.Key` は項目番号の文字列、フィールドは `"text"` 1 つ)。
- `Match`: `Engine.Search(ctx, query)`。`ErrSuperseded` は空の結果として返す。
  `Result.Highlights` のバイト範囲 `[Start, End)` を、ここで文字
  (rune)インデックスの列に直して `Positions` にする。スコアは
  `Tier` と `Cost` から作る(小さいほどよいので符号を反転する)。
- `unit` の既定は `'line'`。kasane は一致範囲を返すので、行単位で渡すと
  日本語の「単語」を切り出す正規表現が要らない。
- `ResultLimit` は画面上の候補数より大きく取る(既定 50 では足りない)。
- **別の Go モジュールにする** (`engine/kasane/go.mod`)。本体の
  `anymotion` パッケージは純 Go に保ち、kasane を使わない利用者に cgo や
  C コンパイラを要求しないため。

**goda エンジン固有の注意**

- 初回の自動ビルドは cgo 込みで時間がかかる。ジャンプを押した瞬間に
  ビルドが走って固まらないよう、README では `hook_post_update` で
  `goda_anymotion#build()` を呼ぶ設定を勧める。
- バイナリが無い・起動に失敗した・タイムアウトした場合は、goda.vim の
  エラーをそのまま出してジャンプを中止する。代替エンジンには切り替えない(決定)。
- kasane の非対応プラットフォーム(Windows, Intel Mac)では kasane アダプタが
  ビルドできない。設定モジュール側でビルドタグを分けるか、利用者が
  その環境では goda エンジンを使わない。

## 7. Vim / Neovim の差

| 項目 | Vim | Neovim |
|---|---|---|
| 最低バージョン | 9.1 (goda.vim と同じ) | 0.11 (同) |
| ラベル | popup (使い回し) | overlay extmark |
| ハイライト | テキストプロパティ / matchaddpos | extmark |
| ウィンドウ除外 | popup は列挙されない | floating window を除く |
| Lua API | なし | `require('goda_anymotion')` |
| goda 通信 | JSON チャネル | msgpack-rpc |

コアの Vim script は両方で同じものを動かす。`has('nvim')` の分岐は描画層と
ウィンドウ列挙だけに閉じ込める。

## 8. リポジトリ構成(予定)

```
autoload/goda_anymotion.vim            jump(), setup(), 入力ループ
autoload/goda_anymotion/collect.vim    候補の収集
autoload/goda_anymotion/label.vim      ラベル付け
autoload/goda_anymotion/engine.vim     エンジン登録
autoload/goda_anymotion/engine/goda.vim  goda エンジン
autoload/goda_anymotion/render/nvim.vim
autoload/goda_anymotion/render/vim.vim
lua/goda_anymotion.lua                 Neovim 用ラッパー
doc/goda_anymotion.txt
go.mod                                 module github.com/gw31415/goda-anymotion.vim
anymotion/                             Go: Engine, Session, Plugin
engine/kasane/                         Go: kasane アダプタ (別モジュール, cgo)
config/                                設定モジュールのひな形
test/                                  Vim と Neovim での e2e
docs/design.md                         この文書
```

## 9. テスト

- Vim script 部分: Vim と Neovim をヘッドレスで起動し、`feedkeys()` で
  キーを送ってカーソル位置を確かめる。分割ウィンドウ、全角文字、
  wrap、折り畳み、nowrap + 横スクロールを用意する。
- Go 部分: `anymotion` は goda.vim の jsonl トランスポートで単体テスト。
  kasane アダプタは goda-kasane のテストと同じく 3 プラットフォームの CI。
- 性能: 縦分割 4 枚 × 60 行程度の画面で、1 キーあたりの照合と描画が
  16 ms 以内を目安に測る(matchfuzzypos と goda:kasane の両方)。

## 10. 追加で検討すべき点(「他に考慮事項は?」への回答)

設計に反映済みのもの:

1. **Vim/Neovim 両対応の描画差**: Vim には文字に重ねる仮想テキストが無いので
   popup を使う(5.5)。
2. **位置の単位**: `matchfuzzypos()` は文字単位、kasane はバイト単位。
   インターフェースは `matchfuzzypos()` の形と文字単位に合わせ、kasane は
   アダプタで変換する(決定。5.6, 6.1)。
3. **全角文字・タブの表示幅**: ラベルの幅合わせ(5.6)。
4. **折り畳み・conceal・nowrap の横スクロール・wrap の末尾省略**: 見えて
   いない位置を候補から除く(5.1, 5.6)。
5. **大文字ラベルとクエリの衝突**: クエリは大文字を含められず
   smartcase 不可。ラベルは大文字のみに制限(5.4)。
6. **ラベルの安定性**: クエリが伸びても同じ候補には同じラベル(5.3)。
7. **ラベル不足**: 2 文字ラベルは使わず、上位の候補だけに絞る(決定。5.3)。
8. **jumplist**: 移動先ウィンドウで `m'`(5.7)。
9. **ハイライトの設定**: `default link` とカラースキーム変更への追従(5.5)。
10. **goda エンジンの通信コスト**: kasane 自体は同じバイナリ内だが、エディタ
    との 1 キー 1 往復は残る。候補は開始時に 1 回だけ送る(2 章, 6.4)。
11. **goda が使えないとき**: 考慮しない。goda.vim を前提とする(決定。3 章)。
12. **cgo を既定の利用者に押し付けない**: kasane アダプタは別モジュール(6.4)。
13. **Migemo 辞書の置き場所**: 設定モジュールで辞書パスを渡す。辞書の
    同梱・取得方法は別の作業で決める(このプロジェクトの次の作業)。

まだ決めていないもの(判断をお願いしたい、または実装しながら決めたい):

14. **ドット繰り返し**: 今回のジャンプは移動だけなので `.` は関係ないが、
    オペレータ待ちモードを足すときは `repeat.vim` 相当か
    `'operatorfunc'` 経由の実装が要る。ウィンドウを越える移動は
    オペレータと組み合わせられないので `windows: 'current'` 限定になる。
15. **前回のクエリの再利用**: `<CR>` を空クエリで押したら前回のクエリで
    始める、など(flash.nvim の continue に近い)。
16. **IME と `'langmap'`**: `getcharstr()` のループ中は IME の変換も
    `'langmap'` も効かない。日本語はローマ字で打ってエンジン(kasane)に
    読ませる前提にする。この前提で困らないか。
17. ~~Ex コマンドの有無~~ → **置かない。autoload 関数のみ**(決定)。
18. ~~ラベルの前置キー~~ → **置かない**。小文字/大文字の設計で足りる(決定)。
19. ~~自動ジャンプ~~ → **しない**。オプションも設けない(決定)。
20. **プロンプトの表示**: コマンドラインに出すか、カーソル位置に
    フローティングで出すか。`cmdheight=0` の Neovim ではコマンドラインが
    見えない。
21. **特殊なウィンドウ**: quickfix、help、端末、ファイラなどを対象に
    含めるか(既定は含め、floating と端末実行中だけ除く案)。
22. **巨大な画面での性能**: 縦長モニタで多数分割した場合の候補数。
    `matchfuzzypos()` は数千項目なら問題ない見込みだが、goda では `begin` の
    転送量が増える。

## 11. 実装の順番(案)

1. collect + matchfuzzypos + Neovim 描画 + 入力ループ(現在のウィンドウ)
2. 全ウィンドウ対応と jump、jumplist
3. Vim の popup 描画
4. ラベルの安定化
5. Go の `anymotion` パッケージと goda エンジン
6. kasane アダプタ(別モジュール)と設定モジュールのひな形
7. ドキュメントと e2e テスト
