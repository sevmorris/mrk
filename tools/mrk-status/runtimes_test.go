package main

import (
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

// runtimeStub writes a checkout whose lib.sh gives VERSIONS for
// runtime_versions, and runs LATEST for runtime_latest. It returns a file that
// exists once runtime_latest ran.
func runtimeStub(t *testing.T, versions, latest string) (repo, ran string) {
	t.Helper()
	repo = t.TempDir()
	ran = filepath.Join(t.TempDir(), "ran")
	write(t, filepath.Join(repo, "scripts", "lib.sh"),
		"runtime_versions() { printf '"+versions+"'; }\n"+
			"runtime_latest() { echo \"$*\" >> '"+ran+"'; "+latest+"; }\n")
	return repo, ran
}

const (
	rtCurrent = `nvm\tv0.42.0\tv0.42.0\nnode\tv24.24.0\t24\npython\t3.12.16\t3.12.16\n`
	rtBehind  = `nvm\tv0.40.4\tv0.40.4\nnode\tv24.9.0\t24\npython\t3.12.9\t3.12.16\n`
	rtLatest  = `printf 'nvm\tv0.42.0\nnode\tv24.24.0\n'`
)

func lineTexts(lines []statusLine) string { return texts(group{lines: lines}) }

func TestRuntimesUpToDate(t *testing.T) {
	repo, ran := runtimeStub(t, rtCurrent, rtLatest)
	lines := runtimeLines(readRuntimes(repo, t.TempDir()))
	if len(lines) != 1 || lines[0].sev != sevOK ||
		!strings.HasPrefix(lines[0].text, "Node v24.24.0, nvm v0.42.0 and Python 3.12.16 are up to date, checked ") {
		t.Errorf("three current runtimes should be one OK line, got:\n%s", lineTexts(lines))
	}
	if b, _ := os.ReadFile(ran); string(b) != "24\n" {
		t.Errorf("runtime_latest should run once, with Node's major version, got %q", b)
	}
}

// v24.9.0 and 3.12.9 are older than v24.24.0 and 3.12.16 as numbers, and newer
// as text.
func TestRuntimesBehindWarnWithTheirCommands(t *testing.T) {
	repo, _ := runtimeStub(t, rtBehind, rtLatest)
	g := group{lines: runtimeLines(readRuntimes(repo, t.TempDir()))}
	for _, want := range []string{
		"Node v24.9.0 is behind v24.24.0",
		"nvm v0.40.4 is behind v0.42.0",
		"A new Mac would get nvm v0.40.4, not v0.42.0",
		"Python 3.12.9 is behind 3.12.16",
	} {
		if l, ok := line(g, want); !ok || l.sev != sevWarn || l.fix != "" {
			t.Errorf("want the warning %q with no fix to run, got:\n%s", want, texts(g))
		}
	}
	for _, want := range []string{
		"nvm install --reinstall-packages-from=v24.9.0 24",
		"git -C ~/.nvm fetch --depth 1 origin tag v0.42.0 && git -C ~/.nvm checkout v0.42.0",
		"pyenv install 3.12.16",
	} {
		if l, ok := line(g, want); !ok || l.sev != sevInfo {
			t.Errorf("want the command %q, got:\n%s", want, texts(g))
		}
	}
	if _, ok := line(g, "up to date"); ok {
		t.Errorf("nothing is up to date here:\n%s", texts(g))
	}
}

// The versions here are read at every run, and the newest only once a day: an
// update clears its warning at once, with no second ask.
func TestRuntimesKeepTheNewestVersionsForADay(t *testing.T) {
	home := t.TempDir()
	repo, ran := runtimeStub(t, rtBehind, rtLatest)
	readRuntimes(repo, home)
	if !exists(ran) {
		t.Fatal("the first run should ask")
	}
	repo, ran = runtimeStub(t, rtCurrent, "echo no network >&2; return 1")
	if lines := runtimeLines(readRuntimes(repo, home)); exists(ran) || len(lines) != 1 || lines[0].sev != sevOK {
		t.Errorf("within a day the kept versions should serve, asked=%v:\n%s", exists(ran), lineTexts(lines))
	}

	// Older than a day: it asks, and when that fails the kept versions serve,
	// with a note; after a week the note warns.
	for _, c := range []struct {
		age time.Duration
		sev severity
	}{{25 * time.Hour, sevInfo}, {8 * 24 * time.Hour, sevWarn}} {
		old := time.Now().Add(-c.age)
		if err := os.Chtimes(runtimeCache(home), old, old); err != nil {
			t.Fatal(err)
		}
		g := group{lines: runtimeLines(readRuntimes(repo, home))}
		if l, ok := line(g, "could not check for new versions: no network"); !exists(ran) || !ok || l.sev != c.sev {
			t.Errorf("kept %s ago and offline: want a note of severity %v:\n%s", c.age, c.sev, texts(g))
		}
		if _, ok := line(g, "Node v24.24.0, nvm v0.42.0"); !ok {
			t.Errorf("the kept versions should still be compared:\n%s", texts(g))
		}
	}
}

// A new major version as nvm's default makes the kept Node release the wrong
// one to compare with.
func TestRuntimesAskAgainForAnotherNodeMajor(t *testing.T) {
	home := t.TempDir()
	repo, _ := runtimeStub(t, rtCurrent, rtLatest)
	readRuntimes(repo, home)
	repo, ran := runtimeStub(t, `nvm\tv0.42.0\tv0.42.0\nnode\tv26.1.0\t26\n`, `printf 'nvm\tv0.42.0\nnode\tv26.15.1\n'`)
	g := group{lines: runtimeLines(readRuntimes(repo, home))}
	if _, ok := line(g, "Node v26.1.0 is behind v26.15.1"); !ok || !exists(ran) {
		t.Errorf("a new default major should be asked for again:\n%s", texts(g))
	}
}

func TestRuntimesAbsentOrUnreadable(t *testing.T) {
	repo, ran := runtimeStub(t, `python\t3.12.16\t3.12.16\n`, rtLatest)
	lines := runtimeLines(readRuntimes(repo, t.TempDir()))
	if exists(ran) || len(lines) != 1 || lines[0].text != "Python 3.12.16 is up to date" {
		t.Errorf("with no nvm there is nothing to ask for, asked=%v:\n%s", exists(ran), lineTexts(lines))
	}
	if lines := runtimeLines(runtimeReading{}); len(lines) != 0 {
		t.Errorf("a Mac with none of the three has no line, got:\n%s", lineTexts(lines))
	}
	repo, _ = runtimeStub(t, rtCurrent, "echo nonsense")
	g := group{lines: runtimeLines(readRuntimes(repo, t.TempDir()))}
	if l, ok := line(g, "could not check"); !ok || l.sev != sevWarn {
		t.Errorf("an answer with no version, and none kept, should warn:\n%s", texts(g))
	}
	if l := runtimeLines(runtimeReading{err: errors.New("no lib.sh")}); len(l) != 1 || l[0].sev != sevWarn {
		t.Errorf("a failed read should warn, got:\n%s", lineTexts(l))
	}
}

// The network check stops at its timeout, git and curl with it.
func TestRuntimesTimeout(t *testing.T) {
	defer func(d time.Duration) { runtimeTimeout = d }(runtimeTimeout)
	runtimeTimeout = 200 * time.Millisecond
	repo, _ := runtimeStub(t, rtCurrent, "sleep 20")
	start := time.Now()
	r := readRuntimes(repo, t.TempDir())
	if r.latestErr == nil || !strings.Contains(r.latestErr.Error(), "no answer in") || time.Since(start) > 5*time.Second {
		t.Errorf("want a timeout, got %v after %s", r.latestErr, time.Since(start))
	}
}

// lib.sh's own two functions, with nvm, pyenv, git and curl stubbed.
func TestRuntimeFunctionsInLib(t *testing.T) {
	root, err := filepath.Abs("../..")
	if err != nil {
		t.Fatal(err)
	}
	home, bin := t.TempDir(), t.TempDir()
	write(t, filepath.Join(home, ".nvm", "nvm.sh"),
		"nvm() { case \"$*\" in --version) echo 0.40.4 ;; 'version default') echo v24.21.0 ;; esac; }\n")
	writeScript(t, filepath.Join(bin, "pyenv"),
		"#!/bin/sh\ncase \"$*\" in 'latest -k 3.12') echo 3.12.16 ;; 'latest 3.12') echo 3.12.15 ;; esac\n")
	// Newest first, as --sort gives them; a tag that is no release is passed over.
	writeScript(t, filepath.Join(bin, "git"),
		"#!/bin/sh\nprintf 'a\\trefs/tags/v0.43.0-rc.1\\nb\\trefs/tags/v0.42.0\\nc\\trefs/tags/v0.9.0\\n'\n")
	writeScript(t, filepath.Join(bin, "curl"),
		"#!/bin/sh\nfor u; do :; done\n[ \"$u\" = https://nodejs.org/dist/latest-v24.x/SHASUMS256.txt ] || exit 22\n"+
			"printf 'aa  node-v24.24.0-aix-ppc64.tar.gz\\nbb  node-v24.24.0.pkg\\n'\n")
	t.Setenv("HOME", home)
	t.Setenv("PATH", bin+":"+os.Getenv("PATH"))

	pin, err := bashLib(root, `sed -nE 's/^NVM_VERSION="(.*)"/\1/p' "$1/scripts/post-install"`, root)
	if err != nil || versionParts(strings.TrimSpace(pin)) == nil {
		t.Fatalf("post-install's NVM_VERSION: %q, %v", pin, err)
	}
	// set -eu, as mrk's scripts have it.
	out, err := bashLib(root, `set -eu; runtime_versions "$1"`, root)
	want := "nvm\tv0.40.4\t" + strings.TrimSpace(pin) + "\nnode\tv24.21.0\t24\npython\t3.12.15\t3.12.16\n"
	if err != nil || out != want {
		t.Errorf("runtime_versions gave %q, %v; want %q", out, err, want)
	}
	if out, err := bashLib(root, "runtime_latest 24"); err != nil || out != "nvm\tv0.42.0\nnode\tv24.24.0\n" {
		t.Errorf("runtime_latest gave %q, %v", out, err)
	}
	if out, err := bashLib(root, "runtime_latest 99"); err == nil || out != "" || !strings.Contains(err.Error(), "no Node 99 release") {
		t.Errorf("runtime_latest with no such Node gave %q, %v", out, err)
	}
}
