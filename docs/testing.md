# Tests

```sh
test/run.py vim       # or nvim: e2e in a pseudo terminal
go test ./...         # the anymotion package and the engines (cgo for engines/kasane)
```

The engines of goda are tested with `test/goda`, a binary with a small engine
in pure Go (`goda:substr`):

```sh
go build -o /tmp/goda-anymotion-test ./test/goda
GODA_ANYMOTION_GODA=/path/to/goda.vim GODA_ANYMOTION_BIN=/tmp/goda-anymotion-test test/run.py nvim
```
