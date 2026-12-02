// Package test runs the e2e tests of test/run.vim in Vim and Neovim, each in
// a pseudo terminal, with the engine goda:substr of test/goda.
//
//	go test ./test
//
// An editor that is not installed is skipped. GODA_ANYMOTION_TEST=<pattern>
// runs only the tests of run.vim whose names match.
package test

import (
	"bytes"
	"context"
	"errors"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/creack/pty"
)

func TestE2E(t *testing.T) {
	godaDir := goOutput(t, "list", "-m", "-f", "{{.Dir}}", "github.com/Shougo/goda.vim")
	bin := filepath.Join(t.TempDir(), "goda-anymotion-test")
	goOutput(t, "build", "-o", bin, "./goda")

	for _, editor := range []string{"vim", "nvim"} {
		t.Run(editor, func(t *testing.T) {
			path, err := exec.LookPath(editor)
			if err != nil {
				t.Skipf("%s is not installed", editor)
			}
			run(t, path, editor == "nvim", godaDir, bin)
		})
	}
}

// run runs run.vim in the editor and reports each failure it wrote.
func run(t *testing.T, editor string, nvim bool, godaDir, bin string) {
	script, err := filepath.Abs("run.vim")
	if err != nil {
		t.Fatal(err)
	}
	result := filepath.Join(t.TempDir(), "result.txt")
	args := []string{"-N", "-u", "NONE", "-i", "NONE", "-S", script}
	if nvim {
		args = []string{"--clean", "-S", script}
	}

	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	cmd := exec.CommandContext(ctx, editor, args...)
	cmd.Env = append(os.Environ(),
		"TERM=xterm-256color",
		"GODA_ANYMOTION_RESULT="+result,
		"GODA_ANYMOTION_GODA="+godaDir,
		"GODA_ANYMOTION_BIN="+bin,
	)
	f, err := pty.StartWithSize(cmd, &pty.Winsize{Rows: 30, Cols: 100})
	if err != nil {
		t.Fatal(err)
	}
	defer f.Close()
	go io.Copy(io.Discard, f) // The screen is not looked at, but must be read.
	err = cmd.Wait()
	if ctx.Err() != nil {
		t.Fatal("timed out")
	}

	data, rerr := os.ReadFile(result)
	if rerr != nil {
		t.Fatalf("no result (the editor failed to run the tests: %v)", errors.Join(err, rerr))
	}
	lines := strings.Split(strings.TrimRight(string(data), "\n"), "\n")
	ran, _ := strconv.Atoi(strings.TrimPrefix(lines[len(lines)-1], "# "))
	for _, e := range lines[:len(lines)-1] {
		t.Error(e)
	}
	if ran == 0 {
		t.Fatal("no test ran")
	}
	t.Logf("%d tests", ran)
}

// goOutput runs the go command in the directory of the test.
func goOutput(t *testing.T, args ...string) string {
	t.Helper()
	var stderr bytes.Buffer
	cmd := exec.Command("go", args...)
	cmd.Stderr = &stderr
	out, err := cmd.Output()
	if err != nil {
		t.Fatalf("go %s: %v\n%s", strings.Join(args, " "), err, stderr.String())
	}
	return strings.TrimSpace(string(out))
}
