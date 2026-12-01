# goda-anymotion.vim

画面に見えている任意の位置(分割したウィンドウをまたいで)へ、小文字で絞り込み
大文字のラベルで飛ぶ Vim/Neovim プラグイン。fuzzy-motion.vim の代わりとして
作る。照合エンジンは差し替えられる(既定は Vim 組み込みの `matchfuzzypos()`、
[goda.vim](https://github.com/Shougo/goda.vim) のバイナリに
[goda-kasane](https://github.com/gw31415/goda-kasane) を組み込んだものも使える)。

まだ設計段階で、実装はない。設計は [docs/design.md](docs/design.md)。
