package main

// nvm, Node and the pyenv Python, for Upkeep. Nothing that make update runs
// upgrades them, and until 2026-12-23 nothing on the dashboard read them: Node
// was three security releases behind that day, and the nvm that post-install
// cloned had published vulnerabilities (audit 26, DD-1 and DD-2).
//
// runtime_versions in lib.sh reads what this Mac has, at every run. The newest
// nvm and Node are on the network, so runtime_latest asks for them at most once
// in runtimeMaxAge, and mrk-status keeps its answer. pyenv holds its own list of
// Pythons, so that one needs no network.
//
// The lines have no fix to run. A new Node or Python starts without the packages
// of the old one, and virtual environments can point at the old Python, so a
// line under each warning gives the command instead.

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"syscall"
	"time"
)

const (
	// runtimeMaxAge is how long the newest versions stand in for a new check.
	runtimeMaxAge = 24 * time.Hour
	// runtimeStaleAfter is the age at which versions that could not be checked
	// again warn. A Mac that is offline for a day is not a fault.
	runtimeStaleAfter = 7 * 24 * time.Hour
)

// runtimeTimeout bounds the network check. A variable so the tests can make it
// short.
var runtimeTimeout = 30 * time.Second

func runtimeCache(home string) string {
	return filepath.Join(home, "Library", "Caches", "mrk", "runtime-latest")
}

type runtimeReading struct {
	nvm, nvmPin         string // here, and what post-install clones
	node, nodeMajor     string // nvm's default, and its major version
	python, pythonKnown string // here, and the newest pyenv knows
	latestNvm           string
	latestNode          string
	at                  time.Time // when the newest nvm and Node were asked for
	latestErr           error     // the last ask failed; at may still be set
	err                 error
}

func readRuntimes(repoRoot, home string) runtimeReading {
	out, err := bashLib(repoRoot, `runtime_versions "$1"`, repoRoot)
	if err != nil {
		return runtimeReading{err: err}
	}
	var r runtimeReading
	for _, l := range strings.Split(out, "\n") {
		f := strings.Split(l, "\t")
		if len(f) < 3 {
			continue
		}
		switch f[0] {
		case "nvm":
			r.nvm, r.nvmPin = f[1], f[2]
		case "node":
			r.node, r.nodeMajor = f[1], f[2]
		case "python":
			r.python, r.pythonKnown = f[1], f[2]
		}
	}
	if r.node == "" {
		return r
	}

	cache := runtimeCache(home)
	if fi, err := os.Stat(cache); err == nil {
		if b, err := os.ReadFile(cache); err == nil && r.takeLatest(b) {
			r.at = fi.ModTime()
			if age := now().Sub(r.at); age >= 0 && age < runtimeMaxAge {
				return r
			}
		}
	}
	b, err := runRuntimeLatest(repoRoot, r.nodeMajor)
	switch {
	case err != nil:
		r.latestErr = err
	case !r.takeLatest(b):
		r.latestErr = errors.New("runtime_latest gave no version")
	default:
		r.at = now()
		saveCache(cache, b)
	}
	return r
}

// takeLatest reads the lines of runtime_latest. It takes both versions or
// neither, and refuses a Node of another major version: nvm's default moved
// since the lines were kept.
func (r *runtimeReading) takeLatest(b []byte) bool {
	v := map[string]string{}
	for _, l := range strings.Split(string(b), "\n") {
		if name, version, ok := strings.Cut(l, "\t"); ok {
			v[name] = version
		}
	}
	if versionParts(v["nvm"]) == nil || versionParts(v["node"]) == nil ||
		!strings.HasPrefix(v["node"], "v"+r.nodeMajor+".") {
		return false
	}
	r.latestNvm, r.latestNode = v["nvm"], v["node"]
	return true
}

// runRuntimeLatest runs lib.sh's runtime_latest. It waits on git and curl, so
// on a timeout the whole process group is stopped.
func runRuntimeLatest(repoRoot, major string) ([]byte, error) {
	ctx, cancel := context.WithTimeout(context.Background(), runtimeTimeout)
	defer cancel()
	cmd := exec.CommandContext(ctx, "bash", "-c",
		`source "$1/scripts/lib.sh" || exit 1; runtime_latest "$2"`, "bash", repoRoot, major)
	cmd.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}
	cmd.Cancel = func() error { return syscall.Kill(-cmd.Process.Pid, syscall.SIGTERM) }
	cmd.WaitDelay = 5 * time.Second
	var stderr bytes.Buffer
	cmd.Stderr = &stderr
	out, err := cmd.Output()
	switch {
	case errors.Is(ctx.Err(), context.DeadlineExceeded):
		return nil, fmt.Errorf("no answer in %s", runtimeTimeout)
	case err != nil:
		return nil, errors.New(failReason(stderr.String(), err))
	}
	return out, nil
}

// versionParts is the numbers of a version such as v24.24.0 or 3.12.16, or nil
// for anything else.
func versionParts(v string) []int {
	fs := strings.Split(strings.TrimPrefix(v, "v"), ".")
	if len(fs) != 3 {
		return nil
	}
	ns := make([]int, 3)
	for i, f := range fs {
		n, err := strconv.Atoi(f)
		if err != nil {
			return nil
		}
		ns[i] = n
	}
	return ns
}

// behind says whether version a is older than b. Two versions of which one
// cannot be read are not compared.
func behind(a, b string) bool {
	x, y := versionParts(a), versionParts(b)
	if x == nil || y == nil {
		return false
	}
	for i := range x {
		if x[i] != y[i] {
			return x[i] < y[i]
		}
	}
	return false
}

// runtimeLines are Upkeep's lines for the three: one ✓ line for those that are
// current, and for each that is behind a warning with its command under it.
func runtimeLines(r runtimeReading) []statusLine {
	if r.err != nil {
		return []statusLine{sl(sevWarn, "Node, nvm and Python: cannot read their versions: "+r.err.Error())}
	}
	var lines []statusLine
	var current []string
	checked := ""
	if !r.at.IsZero() {
		checked = ", checked " + ago(now().Sub(r.at))
	}

	switch {
	case r.node == "" || r.latestNode == "":
	case behind(r.node, r.latestNode):
		lines = append(lines,
			sl(sevWarn, fmt.Sprintf("Node %s is behind %s%s", r.node, r.latestNode, checked)),
			sl(sevInfo, fmt.Sprintf("  to update: nvm install --reinstall-packages-from=%s %s", r.node, r.nodeMajor)))
	default:
		current = append(current, "Node "+r.node)
	}

	switch {
	case r.nvm == "" || r.latestNvm == "":
	case behind(r.nvm, r.latestNvm):
		lines = append(lines,
			sl(sevWarn, fmt.Sprintf("nvm %s is behind %s%s", r.nvm, r.latestNvm, checked)),
			sl(sevInfo, fmt.Sprintf("  to update: git -C ~/.nvm fetch --depth 1 origin tag %[1]s && git -C ~/.nvm checkout %[1]s", r.latestNvm)))
	default:
		current = append(current, "nvm "+r.nvm)
	}
	if behind(r.nvmPin, r.latestNvm) {
		lines = append(lines, sl(sevWarn, fmt.Sprintf(
			"A new Mac would get nvm %s, not %s: NVM_VERSION and NVM_COMMIT in scripts/post-install", r.nvmPin, r.latestNvm)))
	}

	switch {
	case r.python == "":
	case behind(r.python, r.pythonKnown):
		lines = append(lines,
			sl(sevWarn, fmt.Sprintf("Python %s is behind %s, the newest that pyenv knows", r.python, r.pythonKnown)),
			sl(sevInfo, fmt.Sprintf("  to update: pyenv install %s, then install the pip packages of %s in it", r.pythonKnown, r.python)))
	default:
		current = append(current, "Python "+r.python)
	}

	if len(current) > 0 {
		verb := " are"
		if len(current) == 1 {
			verb = " is"
		}
		if len(current) == 1 && strings.HasPrefix(current[0], "Python ") {
			checked = "" // pyenv's own list, not the network check
		}
		lines = append(lines, sl(sevOK, andList(current)+verb+" up to date"+checked))
	}
	if r.latestErr != nil {
		sev := sevInfo
		if r.at.IsZero() || now().Sub(r.at) >= runtimeStaleAfter {
			sev = sevWarn
		}
		lines = append(lines, sl(sev, "Node and nvm: could not check for new versions: "+r.latestErr.Error()))
	}
	return lines
}
