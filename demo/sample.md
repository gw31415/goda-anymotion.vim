# goda-anymotion.vim

画面に見えている語へ、数文字とラベルで移動します。
ウィンドウをまたいでも、フローティングウィンドウでも同じです。

## 日本語の検索

漢字の語にもローマ字で届きます。検索エンジンは差し替えられます。
同じ行に何度出てきても、それぞれにラベルが付きます。
日本語の文章でも、英語の文章でも使えます。

## Quick start

    nnoremap s <Cmd>call goda_anymotion#jump()<CR>

Type a few letters of a word, then its label to jump there.
The matcher is pluggable: matchfuzzypos() or an engine written in Go.
