# The demo GIF of the README: vhs docs/demo.tape (from the root of the
# repository), with ttyd and HackGen Console NF installed. Set the paths of
# docs/demo/init.lua in docs/demo/env.sh (see env.sh.example): onedark.nvim,
# goda.vim, this repository, and a configuration module with the engine
# kasane and its binary.
Output docs/demo.gif

Set Shell "bash"
Set FontFamily "HackGen Console NF"
Set FontSize 22
Set Width 1280
Set Height 760
Set Padding 24
Set Theme "OneDark"
Set TypingSpeed 120ms

Hide
Type "source docs/demo/env.sh && clear" Enter
Type "nvim -u docs/demo/init.lua docs/demo/sample.md" Enter
Sleep 2s
Show

Sleep 1s
# Romaji to kanji: kensa -> 検索
Type "s"
Sleep 600ms
Type "kensa"
Sleep 1.5s
Type "A"
Sleep 1.2s

# nihongo -> 日本語 (the second one)
Type "s"
Sleep 600ms
Type "nihongo"
Sleep 1.5s
Type "S"
Sleep 1.2s

# A word in English, then its label
Type "s"
Sleep 600ms
Type "plug"
Sleep 1.5s
Enter
Sleep 1.5s

Hide
Type ":qa!" Enter
