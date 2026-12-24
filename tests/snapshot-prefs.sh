#!/usr/bin/env bash
# snapshot-prefs.sh — prove that snapshot-prefs leaves out a plist that changed
# only in keys that change on their own, makes no commit when that is all that
# changed, and that --dry-run commits, pushes and writes nothing. And that a
# commit whose push failed is pushed by the next run, also when that run finds
# nothing new: "No changes to push." must mean the remote has the last commit.
# And that --check shows the same commit as lines, file, key and change, with
# nothing else on stdout and nothing written.
#
# The named apps are config/app-prefs.tsv. The committed table must be one app
# a line, in byte order, each domain and file once, and every PREFS_NOISE rule
# for a top-level plist must name a file of it. A copy of the script that reads
# a bad table must stop before it exports anything.
#
# Big Louie Browser is saved by PREFS_KEEP: its settings reach mrk-prefs, and
# the names of sites, the marks for work whose result is kept elsewhere, and a
# key no rule names do not.
#
# Until 2026-09-30 any difference from the last commit made a commit, and in
# the sixty snapshots before then a plist had changed in nothing but update
# check times, window positions, launch counters and the like 274 times.
#
# Each case runs the real snapshot-prefs under a throwaway HOME, with defaults
# a stub first on PATH: it knows four io.github.sevmorris.* domains, written
# here as plists, and answers read, export and domains for those alone, so
# every named app is skipped as having no preferences, here or on a Mac that
# has it installed. PREFS_REPO is a scratch bare repository, cloned into the
# throwaway ~/.mrk/preferences on the first run.
# Nothing reaches the real HOME, the network or any preferences.
# snapshot-prefs needs bash 4, and hands itself to Homebrew's when it is run
# under an older one. ci-check runs it.

set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# shellcheck source=../scripts/lib.sh
source "$REPO_ROOT/scripts/lib.sh"

fails=0
pass() { ok "$*"; }
fail() { err "$*"; fails=$((fails + 1)); }

REAL_GIT="$(command -v git)" || { fail "git not found"; exit 1; }
command -v python3 >/dev/null || { fail "python3 not found"; exit 1; }

W=$(mrk_mktemp_d) || exit 1
W=$(cd "$W" && pwd -P)
trap 'rm -rf "$W"' EXIT
H="$W/home"           # the throwaway HOME
S="$W/stubs"          # first on PATH
D="$W/domains"        # what the stub defaults holds
ORIGIN="$W/prefs.git" # PREFS_REPO
P="$H/.mrk/preferences"
mkdir -p "$H" "$S" "$D"
: > "$W/calls"

# ── Stubs ────────────────────────────────────────────────────────────────────

cat > "$S/defaults" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >> "$W/calls"
case "\$1" in
  domains) cat "$W/domain-list" ;;
  read)    [ -f "$D/\$2.plist" ] ;;
  export)  [ -f "$W/fail-export" ] && [ "\$2" = "\$(cat "$W/fail-export")" ] && exit 1
           [ -f "$D/\$2.plist" ] && cp "$D/\$2.plist" "\$3" ;;
  *)       exit 1 ;;
esac
EOF
chmod +x "$S/defaults"
# ls refuses the Preferences directory of each container that \$W/deny names,
# as macOS refuses another app's container to a process without permission to
# get the data of other apps, and lists anything else.
cat > "$S/ls" <<EOF
#!/bin/sh
for a in "\$@"; do
  for d in \$(cat "$W/deny" 2>/dev/null); do
    if [ "\$a" = "$H/Library/Containers/\$d/Data/Library/Preferences" ]; then
      echo "ls: \$a: Operation not permitted" >&2; exit 1
    fi
  done
done
exec /bin/ls "\$@"
EOF
chmod +x "$S/ls"
# macOS has plutil; elsewhere the fixtures are xml1 already.
if ! command -v plutil >/dev/null 2>&1; then
  printf '#!/bin/sh\nexit 0\n' > "$S/plutil"; chmod +x "$S/plutil"
fi
ln -s "$BASH" "$S/bash"
ln -s "$REAL_GIT" "$S/git"

# fixtures THEME MODE TICK ORDER [WORD...] — write the domains. THEME and MODE
# are settings; TICK drives every key that changes on its own (Sparkle's check
# time, a window frame, launch counters at the top and nested, MBM's update
# check, and the pane Dipstick shows); ORDER 1 writes the
# same JSON and archived dictionary in another order. gamma adds a domain
# holding nothing but a Sparkle time; no-theme takes Alpha's theme out;
# beta-keys adds four keys to Beta: one plain, and one each with a tab, a
# newline and a backslash in its name.
cat > "$W/fixtures.py" <<'PY'
import datetime, json, plistlib, sys
from plistlib import UID
d, theme, mode, tick, order = sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4]), int(sys.argv[5])
words = set(sys.argv[6:])
gamma = "gamma" in words
t = datetime.datetime(2026, 9, 1) + datetime.timedelta(hours=tick)
def archive(pairs):
    objs, ks, vs = ["$null"], [], []
    for k, v in pairs:
        objs.append(k); ks.append(UID(len(objs) - 1))
        objs.append(v); vs.append(UID(len(objs) - 1))
    objs.append({"$classes": ["NSDictionary", "NSObject"], "$classname": "NSDictionary"})
    objs.append({"NS.keys": ks, "NS.objects": vs, "$class": UID(len(objs) - 1)})
    return plistlib.dumps({"$archiver": "NSKeyedArchiver", "$version": 100000,
                           "$objects": objs, "$top": {"root": UID(len(objs) - 1)}}, fmt=plistlib.FMT_BINARY)
pairs = [("x", 1), ("y", 2)]
blob = {"a": 1, "b": 2}
if order:
    pairs.reverse(); blob = {"b": 2, "a": 1}
domains = {
    "io.github.sevmorris.Alpha": {
        "theme": theme, "SULastCheckTime": t, "NSWindow Frame Main": f"{tick} 0 800 600 0 0 1512 945 ",
        "launchCount": tick, "panel": {"launchCount": tick, "width": 300},
        "blob": json.dumps(blob).encode(), "archive": archive(pairs)},
    "io.github.sevmorris.BackupRestore": {"BackupSettings": "kept", "MBM_lastUpdateCheckDate": t},
    "io.github.sevmorris.Dipstick": {"selectedPane": ["dock", "defaults", "loginItems", "preferences"][tick % 4],
                                     "consoleStyle": "amber"},
    "io.github.sevmorris.Beta": {"mode": mode},
    "io.github.sevmorris.KeyVault": {"CollapsedNoteCategories": ["Work"]},
}
if gamma:
    domains["io.github.sevmorris.Gamma"] = {"SULastCheckTime": t}
if "no-theme" in words:
    del domains["io.github.sevmorris.Alpha"]["theme"]
if "beta-keys" in words:
    domains["io.github.sevmorris.Beta"].update({"extra": 1, "two\twords": "x", "line\nbreak": "y", "back\\slash": "z"})
for name, value in domains.items():
    with open(f"{d}/{name}.plist", "wb") as f:
        plistlib.dump(value, f, fmt=plistlib.FMT_XML)
print(", ".join(domains))
PY
fixtures() { python3 "$W/fixtures.py" "$D" "$@" > "$W/domain-list"; }

ENV=(env -i HOME="$H" PATH="$S:/usr/bin:/bin:/usr/sbin:/sbin" TMPDIR="${TMPDIR:-/tmp}" TERM=dumb
     PREFS_REPO="$ORIGIN" NONINTERACTIVE=1
     GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1
     GIT_AUTHOR_NAME=test GIT_AUTHOR_EMAIL=test@test.invalid
     GIT_COMMITTER_NAME=test GIT_COMMITTER_EMAIL=test@test.invalid)

# snap [ARGS] — snapshot-prefs. Output in $W/out, exit status in RC.
RC=0
snap() {
  "${ENV[@]}" "$REPO_ROOT/scripts/snapshot-prefs" "$@" > "$W/out" 2>&1
  RC=$?
}
# check [ARGS] — snapshot-prefs --check. stdout in $W/check, stderr in
# $W/check.err, exit status in RC. Each run's lines are added to
# $W/contract.lines, which the end of this test holds to scripts/mrk-contract.
check() {
  "${ENV[@]}" "$REPO_ROOT/scripts/snapshot-prefs" --check "$@" > "$W/check" 2> "$W/check.err"
  RC=$?
  cat "$W/check" >> "$W/contract.lines"
}
show_check() { sed 's/^/    stdout: /' "$W/check"; sed 's/^/    stderr: /' "$W/check.err"; }
# lines LINE... — the lines given, as --check would show them
lines()    { printf '%s\n' "$@"; }
show()     { sed 's/^/    /' "$W/out"; }
pushed()   { "$REAL_GIT" -C "$ORIGIN" rev-list --count --all 2>/dev/null || echo 0; }
# last_files — the files the last commit pushed changed
last_files() { "$REAL_GIT" -C "$ORIGIN" show --format= --name-only HEAD 2>/dev/null; }
clean()    { [[ -z "$("$REAL_GIT" -C "$P" status --porcelain)" ]]; }
# fingerprint — HEAD, status, and every file's content in ~/.mrk/preferences
fingerprint() {
  { "$REAL_GIT" -C "$P" rev-parse HEAD; "$REAL_GIT" -C "$P" status --porcelain
    (cd "$P" && find . -type f -not -path './.git/*' | LC_ALL=C sort | while IFS= read -r f; do cksum "$f"; done)
  } | cksum
}
pushed_value() { # FILE KEY — KEY's value in the pushed copy of sevmorris-apps/FILE
  "$REAL_GIT" -C "$ORIGIN" show "HEAD:sevmorris-apps/$1" | python3 -c 'import plistlib,sys; print(plistlib.loads(sys.stdin.buffer.read()).get(sys.argv[1]))' "$2"
}

"$REAL_GIT" init -q --bare "$ORIGIN"

# ── 1. The first run: everything committed and pushed ────────────────────────

fixtures dark a 0 0
snap
if (( RC == 0 )) && [[ "$(pushed)" == 1 ]] && grep -qx 'sevmorris-apps/io.github.sevmorris.Alpha.plist' < <(last_files) \
   && grep -q 'io.github.sevmorris.Beta.plist (new)' "$W/out" && clean; then
  pass "the first run commits and pushes every export"
else
  fail "the first run: rc $RC, $(pushed) commit(s) pushed"; show
fi

# ── 2. Nothing changed: no commit ────────────────────────────────────────────

snap
if (( RC == 0 )) && [[ "$(pushed)" == 1 ]] && grep -q 'No changes to push' "$W/out" && ! grep -q 'Left out' "$W/out"; then
  pass "nothing changed: no commit"
else
  fail "nothing changed: rc $RC, $(pushed) commit(s)"; show
fi

# ── 3. Only keys that change on their own: no commit, the tree left clean ────

fixtures dark a 1 1
snap
if (( RC == 0 )) && [[ "$(pushed)" == 1 ]] && grep -q 'No changes to push' "$W/out" \
   && grep -q 'Left out, changed only in keys that change on their own: .*io.github.sevmorris.Alpha.plist' "$W/out" \
   && grep -q 'io.github.sevmorris.BackupRestore.plist' "$W/out" \
   && grep -q 'io.github.sevmorris.Dipstick.plist' "$W/out" && clean; then
  pass "only self-changing keys, JSON and an archive reordered: no commit, and the tree left clean"
else
  fail "only self-changing keys: rc $RC, $(pushed) commit(s), status: $("$REAL_GIT" -C "$P" status --porcelain | tr '\n' ' ')"; show
fi

# ── 4. One real change beside them: only that plist committed ────────────────

fixtures dark b 2 0
snap
if (( RC == 0 )) && [[ "$(pushed)" == 2 && "$(last_files)" == "sevmorris-apps/io.github.sevmorris.Beta.plist" ]] \
   && grep -q 'io.github.sevmorris.Beta.plist: mode' "$W/out" && clean; then
  pass "a real change in one plist: that one committed, the others left out"
else
  fail "a real change in one plist: rc $RC, last commit: $(last_files | tr '\n' ' ')"; show
fi

# ── 5. A real change and a self-changing one in the same plist: committed whole

fixtures light b 3 0
snap
t3="2026-09-01 03:00:00"
if (( RC == 0 )) && [[ "$(pushed)" == 3 ]] && [[ "$(pushed_value io.github.sevmorris.Alpha.plist theme)" == light ]] \
   && [[ "$(pushed_value io.github.sevmorris.Alpha.plist SULastCheckTime)" == "$t3" ]] \
   && grep -q 'io.github.sevmorris.Alpha.plist: theme$' "$W/out"; then
  pass "a real change beside a self-changing key: the plist committed whole, and only the real key reported"
else
  fail "a real change beside a self-changing key: rc $RC, theme $(pushed_value io.github.sevmorris.Alpha.plist theme), SULastCheckTime $(pushed_value io.github.sevmorris.Alpha.plist SULastCheckTime)"; show
fi

# ── 6. --dry-run with a real change: reported, nothing written ───────────────

fixtures light c 4 1
before=$(fingerprint)
snap --dry-run
if (( RC == 0 )) && [[ "$(pushed)" == 3 && "$(fingerprint)" == "$before" ]] \
   && grep -q 'Would commit 1 file(s)' "$W/out" && grep -q 'io.github.sevmorris.Beta.plist: mode' "$W/out" \
   && grep -q 'Left out, .*io.github.sevmorris.Alpha.plist' "$W/out" && grep -q 'nothing was committed or pushed' "$W/out"; then
  pass "--dry-run: reports the commit it would make, and ~/.mrk/preferences and the remote are as they were"
else
  fail "--dry-run: rc $RC, $(pushed) commit(s), tree $([[ "$(fingerprint)" == "$before" ]] && echo unchanged || echo CHANGED)"; show
fi

# ── 7. -n with only self-changing keys: nothing to commit ────────────────────

fixtures light b 5 1
before=$(fingerprint)
snap -n
if (( RC == 0 )) && [[ "$(pushed)" == 3 && "$(fingerprint)" == "$before" ]] && grep -q 'No changes to push' "$W/out"; then
  pass "-n with only self-changing keys: nothing to commit, nothing written"
else
  fail "-n with only self-changing keys: rc $RC"; show
fi

# ── 7b. --check: the commit as lines, and nothing else ───────────────────────

# The last commit holds Alpha light and Beta b. One real change, beside keys
# that change on their own: the line for that key alone.
P_A=sevmorris-apps/io.github.sevmorris.Alpha.plist
P_B=sevmorris-apps/io.github.sevmorris.Beta.plist
n_pushed=$(pushed)
before=$(fingerprint)
fixtures light c 5 1
check
if (( RC == 0 )) && [[ "$(cat "$W/check")" == "$(lines "$P_B"$'\t'mode$'\t'changed)" ]] \
   && [[ "$(pushed)" == "$n_pushed" && "$(fingerprint)" == "$before" ]] && grep -q 'Left out, .*Alpha.plist' "$W/check.err"; then
  pass "--check: one line, file, key and changed, for the real change; the plist that changed on its own left out; nothing written"
else
  fail "--check with one real change: rc $RC"; show_check
fi

# on_tty OUT CMD... — CMD with stdout in OUT and stderr on a terminal from
# script(1), as a run from Terminal has it, so lib.sh turns its colours on.
# OUT.tty exists afterwards when stderr was a terminal. Until 2026-10-29 every
# --check here ran with stderr in a file (audit 22, Z-13).
on_tty() {
  local out=$1; shift
  rm -f "$out" "$out.tty"
  # shellcheck disable=SC2016  # expanded by the inner bash
  script -q /dev/null bash -c '[[ -t 2 ]] && : > "$1.tty"; exec > "$1"; shift; exec "$@"' _ "$out" "$@" </dev/null > "$out.term" 2>&1
}
# same_on_tty OUT WANT — OUT is WANT, stderr was a terminal, and OUT holds no
# escape character
same_on_tty() {
  [[ -e "$1.tty" ]] && [[ "$(cat "$1")" == "$2" ]] && ! LC_ALL=C grep -q $'\033' "$1"
}
on_tty "$W/check.tty" "${ENV[@]}" "$REPO_ROOT/scripts/snapshot-prefs" --check
if same_on_tty "$W/check.tty" "$(cat "$W/check")" && [[ "$(fingerprint)" == "$before" ]]; then
  pass "--check with stderr on a terminal: the same line, no colour on stdout, and nothing written"
else
  fail "--check with stderr on a terminal"; sed 's/^/    stdout: /' "$W/check.tty"
fi

# A key deleted, four added, one changed. A tab, a newline and a backslash in
# a key's name are escaped, as on every --check line: \t, \n and \\.
fixtures light c 5 1 no-theme beta-keys
check
want=$(lines "$P_A"$'\t'theme$'\t'deleted "$P_B"$'\t''back\\slash'$'\t'added "$P_B"$'\t'extra$'\t'added \
  "$P_B"$'\t''line\nbreak'$'\t'added "$P_B"$'\t'mode$'\t'changed "$P_B"$'\t''two\twords'$'\t'added)
if (( RC == 0 )) && [[ "$(cat "$W/check")" == "$want" && "$(fingerprint)" == "$before" ]] \
   && ! awk -F'\t' 'NF != 3 { bad = 1 } END { exit !bad }' "$W/check"; then
  pass "--check: deleted, added and changed keys, each on its own line of three fields, in file and key order"
else
  fail "--check with keys added and deleted: rc $RC"; show_check
fi

# Only keys that change on their own: nothing to commit, so no line.
fixtures light b 6 1
check
if (( RC == 0 )) && [[ ! -s "$W/check" && "$(fingerprint)" == "$before" ]] && grep -q 'No changes to push' "$W/check.err"; then
  pass "--check with only self-changing keys: no line, exit 0, and the run's progress on stderr"
else
  fail "--check with only self-changing keys: rc $RC"; show_check
fi

# A new plist: added, with no key. Alpha changed only on its own.
fixtures light b 6 0 gamma
check
if (( RC == 0 )) && [[ "$(cat "$W/check")" == "$(lines sevmorris-apps/io.github.sevmorris.Gamma.plist$'\t'$'\t'added)" ]] \
   && [[ "$(fingerprint)" == "$before" ]]; then
  pass "--check: a new plist is one line, its key empty, added"
else
  fail "--check with a new plist: rc $RC"; show_check
fi

# ── 8. A new plist is committed, whatever it holds ───────────────────────────

fixtures light b 6 0 gamma
snap
if (( RC == 0 )) && [[ "$(pushed)" == 4 ]] && grep -qx 'sevmorris-apps/io.github.sevmorris.Gamma.plist' < <(last_files) \
   && ! grep -q 'Alpha' < <(last_files); then
  pass "a new plist is committed, though it holds only a Sparkle time"
else
  fail "a new plist: rc $RC, last commit: $(last_files | tr '\n' ' ')"; show
fi

# ── 9. -n with a KeyVault copy saved: reported as a removal, nothing written ─

# The state every Mac was in from 2026-09-02 until 2026-09-30, when the group
# export took KeyVault's domain with the rest.
cp "$D/io.github.sevmorris.KeyVault.plist" "$P/sevmorris-apps/"
"${ENV[@]}" git -C "$P" add sevmorris-apps/io.github.sevmorris.KeyVault.plist
"${ENV[@]}" git -C "$P" commit -qm "a KeyVault copy, as the group export saved one"
"${ENV[@]}" git -C "$P" push -q origin HEAD 2>/dev/null
n_pushed=$(pushed)
before=$(fingerprint)
snap -n
if (( RC == 0 )) && [[ "$(pushed)" == "$n_pushed" && "$(fingerprint)" == "$before" ]] \
   && grep -q 'the real run removes it' "$W/out" && grep -q 'io.github.sevmorris.KeyVault.plist (removed)' "$W/out"; then
  pass "-n with a KeyVault copy saved: reported as a removal, and nothing written"
else
  fail "-n with a KeyVault copy saved: rc $RC"; show
fi
check
if (( RC == 0 )) && [[ "$(cat "$W/check")" == "$(lines sevmorris-apps/io.github.sevmorris.KeyVault.plist$'\t'$'\t'deleted)" ]] \
   && [[ "$(pushed)" == "$n_pushed" && "$(fingerprint)" == "$before" ]]; then
  pass "--check with a KeyVault copy saved: one line, its key empty, deleted; nothing written"
else
  fail "--check with a KeyVault copy saved: rc $RC"; show_check
fi

# ── 10. The saved KeyVault copy removed, and the removal pushed ──────────────

snap
if (( RC == 0 )) && [[ "$(pushed)" == $(( n_pushed + 1 )) && "$(last_files)" == "sevmorris-apps/io.github.sevmorris.KeyVault.plist" ]] \
   && ! grep -q KeyVault < <("$REAL_GIT" -C "$ORIGIN" ls-tree -r --name-only HEAD) && clean; then
  pass "a KeyVault copy saved before is removed, and the removal pushed"
else
  fail "the saved KeyVault copy: rc $RC, last commit: $(last_files | tr '\n' ' ')"; show
fi

# ── 11. A push that fails: the commit stays here, and is not called pushed ───

# Cases 11 to 14 are audit 20's X-1. Until 2026-10-01 the run after a failed
# push, when it found nothing new to commit, said "No changes to push." and
# exited 0 with the commit still absent from the remote. And a push that failed
# ended on git's error alone, with nothing to say the commit was kept (X-13).
ahead() { "$REAL_GIT" -C "$P" rev-list --count '@{upstream}..HEAD'; }
n_pushed=$(pushed)
fixtures dark b 7 0 gamma
mv "$ORIGIN" "$ORIGIN.away"
snap
rc_first=$RC
cp "$W/out" "$W/out-first"
# Again with the remote still out of reach, and nothing new to commit: the
# push of the earlier commit fails too, and must not pass for a push.
snap
mv "$ORIGIN.away" "$ORIGIN"
# said_kept FILE RC — mrk's own last word on a failed push, after git's, and
# RC the status git gave, which the line names (X-13)
said_kept() {
  grep -q "The push failed (git exit $2): mrk-prefs does not have the last commit" "$1" \
    && grep -q 'The commit is kept in .*/.mrk/preferences. The next run of snapshot-prefs pushes it' "$1"
}
if (( rc_first != 0 )) && [[ "$(pushed)" == "$n_pushed" && "$(ahead)" == 1 ]] && ! grep -q 'Pushed to' "$W/out-first" \
   && said_kept "$W/out-first" "$rc_first"; then
  pass "a push that fails: git's exit $rc_first, the commit kept here and said to be, and nothing said to be pushed"
else
  fail "a push that fails: rc $rc_first, $(pushed) commit(s) on the remote, $(ahead) ahead"; sed 's/^/    /' "$W/out-first"
fi
if (( RC != 0 && RC == rc_first )) && grep -q 'Pushing 1 commit(s) that an earlier run left unpushed' "$W/out" \
   && ! grep -q 'Pushed to\|No changes to push' "$W/out" && said_kept "$W/out" "$RC"; then
  pass "the run after it, the remote still out of reach: exit $RC, and neither \"Pushed to\" nor \"No changes\""
else
  fail "the run after a failed push, the remote still out of reach: rc $RC"; show
fi

# ── 12. -n after it, with only self-changing keys since: says what would go ──

fixtures dark b 8 1 gamma
before=$(fingerprint)
snap -n
if (( RC == 0 )) && [[ "$(pushed)" == "$n_pushed" && "$(fingerprint)" == "$before" ]] \
   && grep -q 'The real run would push 1 commit(s) that an earlier run left unpushed' "$W/out" \
   && ! grep -q 'No changes to push' "$W/out"; then
  pass "-n with a commit unpushed: says the real run would push it, and pushes nothing"
else
  fail "-n with a commit unpushed: rc $RC, $(pushed) commit(s) on the remote"; show
fi

# ── 13. The real run after it: nothing to commit, and the commit is pushed ───

snap
if (( RC == 0 )) && [[ "$(pushed)" == $(( n_pushed + 1 )) && "$(ahead)" == 0 ]] \
   && [[ "$(pushed_value io.github.sevmorris.Alpha.plist theme)" == dark ]] \
   && grep -q 'Pushing 1 commit(s) that an earlier run left unpushed' "$W/out" \
   && grep -q 'Pushed to' < <(tail -1 "$W/out") && ! grep -q 'No changes to push' "$W/out" && clean; then
  pass "nothing new to commit, one commit unpushed: it is pushed, and the run ends on \"Pushed to\""
else
  fail "an unpushed commit: rc $RC, $(pushed) commit(s) on the remote, $(ahead) ahead, theme $(pushed_value io.github.sevmorris.Alpha.plist theme)"; show
fi
snap
if (( RC == 0 )) && [[ "$(pushed)" == $(( n_pushed + 1 )) ]] && grep -q 'No changes to push' < <(tail -1 "$W/out"); then
  pass "and the run after that: \"No changes to push.\", which now means the remote has the last commit"
else
  fail "the run after the push: rc $RC, $(pushed) commit(s) on the remote"; show
fi

# ── 14. The same on a branch with no upstream: a first push that failed ──────

# A second home, whose ~/.mrk/preferences is a plain directory: snapshot-prefs
# makes it a repository and adds the remote, and a first push that fails leaves
# the branch with no upstream to be ahead of.
H2="$W/home2"
ORIGIN2="$W/prefs2.git"
mkdir -p "$H2/.mrk/preferences"
snap2() {
  "${ENV[@]}" HOME="$H2" PREFS_REPO="$ORIGIN2" "$REPO_ROOT/scripts/snapshot-prefs" > "$W/out" 2>&1
  RC=$?
}
pushed2() { "$REAL_GIT" -C "$ORIGIN2" rev-list --count --all 2>/dev/null || echo 0; }
snap2
rc_first=$RC
"$REAL_GIT" init -q --bare "$ORIGIN2"
snap2
if (( rc_first != 0 && RC == 0 )) && [[ "$(pushed2)" == 1 ]] \
   && grep -q 'Pushing 1 commit(s) that an earlier run left unpushed' "$W/out" && grep -q 'Pushed to' < <(tail -1 "$W/out"); then
  pass "a first push that failed, so no upstream: the next run pushes the commit"
else
  fail "a first push that failed: first rc $rc_first, then rc $RC, $(pushed2) commit(s) on the remote"; show
fi

# ── 14b. A merge left unfinished in ~/.mrk/preferences: both runs refuse ─────

# The dry run exports into a clone, and a clone of a repository stopped
# mid-merge is not mid-merge. So the dry run has a check of its own, made in
# the real directory, and until 2026-10-01 no case here reached it (audit 20,
# X-11): without it a dry run reported a commit the real run would refuse.
: > "$P/.git/MERGE_HEAD"
n_calls=$(wc -l < "$W/calls")
before=$(fingerprint)
snap -n
if (( RC == 1 )) && grep -q 'merge in progress in .*/.mrk/preferences' "$W/out" && grep -q 'Nothing was exported' "$W/out" \
   && [[ "$(wc -l < "$W/calls")" == "$n_calls" && "$(fingerprint)" == "$before" ]]; then
  pass "-n with a merge unfinished there: refused, exit 1, before any export"
else
  fail "-n with a merge unfinished: rc $RC, defaults calls $(wc -l < "$W/calls" | tr -d ' ') (were $(echo "$n_calls" | tr -d ' '))"; show
fi
snap
if (( RC == 1 )) && grep -q 'merge in progress in .*/.mrk/preferences' "$W/out" && grep -q 'Nothing was exported or pushed' "$W/out" \
   && [[ "$(wc -l < "$W/calls")" == "$n_calls" && "$(fingerprint)" == "$before" ]]; then
  pass "the real run with a merge unfinished there: refused the same way"
else
  fail "the real run with a merge unfinished: rc $RC"; show
fi
check
if (( RC == 1 )) && [[ ! -s "$W/check" ]] && grep -q 'merge in progress' "$W/check.err" \
   && [[ "$(wc -l < "$W/calls")" == "$n_calls" && "$(fingerprint)" == "$before" ]]; then
  pass "--check with a merge unfinished there: refused, exit 1, nothing on stdout"
else
  fail "--check with a merge unfinished: rc $RC"; show_check
fi
rm -f "$P/.git/MERGE_HEAD"

# ── 15. An unknown argument: refused before any export ───────────────────────

n_calls=$(wc -l < "$W/calls")
snap --bogus
if (( RC == 2 )) && [[ "$(wc -l < "$W/calls")" == "$n_calls" ]] && grep -q 'unknown argument: --bogus' "$W/out"; then
  pass "an unknown argument exits 2 before anything is exported"
else
  fail "an unknown argument: rc $RC, or defaults was called"; show
fi

check --bogus
if (( RC == 2 )) && [[ ! -s "$W/check" && "$(wc -l < "$W/calls")" == "$n_calls" ]]; then
  pass "--check with an unknown argument exits 2, with nothing on stdout"
else
  fail "--check with an unknown argument: rc $RC"; show_check
fi

# ── 15b. config/app-prefs.tsv ────────────────────────────────────────────────

TABLE="$REPO_ROOT/config/app-prefs.tsv"
entries=$(mrk_config_entries "$TABLE")
n_table=$(grep -c . <<<"$entries")
bad=$(while IFS= read -r l; do why=$(app_prefs_why "$l") || printf '%s (%s); ' "$l" "$why"; done <<<"$entries")
twice=$(awk -F'\t' '{ print "domain " $1; print "file " $2 }' <<<"$entries" | sort | uniq -d | tr '\n' ' ')
if (( n_table > 0 )) && [[ -z "$bad$twice" && "$entries" == "$(LC_ALL=C sort <<<"$entries")" ]]; then
  pass "config/app-prefs.tsv: $n_table apps, one a line, in byte order, each domain and file once"
else
  fail "config/app-prefs.tsv: not one app: ${bad:-none}; listed twice: ${twice:-none}"
fi

# The PREFS_NOISE rules for a top-level plist, such as 'Raycast.plist|…'. A
# rule for a file the table no longer lists is dead, and a renamed file loses
# its rules without a word.
noise_files=$(sed -n '/^PREFS_NOISE=(/,/^)/p' "$REPO_ROOT/scripts/snapshot-prefs" \
  | grep -oE "'[A-Za-z0-9._-]+\.plist\|" | tr -d "'|" | sort -u)
orphans=$(comm -23 <(printf '%s\n' "$noise_files") <(cut -f2 <<<"$entries" | sort -u) | tr '\n' ' ')
if [[ -n "$noise_files" && -z "$orphans" ]]; then
  pass "every PREFS_NOISE rule for a top-level plist names a file of config/app-prefs.tsv ($(grep -c . <<<"$noise_files") files)"
else
  fail "PREFS_NOISE names plists config/app-prefs.tsv does not list: ${orphans:-(no rules found)}"
fi

# A copy of the script, reading a table of its own. Each bad table stops the
# run, exit 1, before defaults is called or ~/.mrk/preferences changes.
C="$W/copy"
mkdir -p "$C/scripts" "$C/config"
cp -p "$REPO_ROOT/scripts/snapshot-prefs" "$REPO_ROOT/scripts/lib.sh" "$C/scripts/"
good="com.example.One	One.plist	/Applications/One.app	One"
refused() {  # refused WHAT TEXT [TABLE-LINE...] — the copy refuses that table
  local what="$1" text="$2"
  shift 2
  if (( $# )); then printf '%s\n' "$@" > "$C/config/app-prefs.tsv"; else rm -f "$C/config/app-prefs.tsv"; fi
  n_calls=$(wc -l < "$W/calls")
  before=$(fingerprint)
  "${ENV[@]}" "$C/scripts/snapshot-prefs" > "$W/out" 2>&1
  RC=$?
  if (( RC == 1 )) && grep -qF -- "$text" "$W/out" && grep -q 'Nothing was exported' "$W/out" \
     && [[ "$(wc -l < "$W/calls")" == "$n_calls" && "$(fingerprint)" == "$before" ]]; then
    pass "$what: refused, exit 1, before any export"
  else
    fail "$what: rc $RC, defaults calls $(( $(wc -l < "$W/calls") - n_calls ))"; show
  fi
}
refused "a line of three fields in the table" "four fields" "$good" $'com.example.Two\tTwo.plist\t/Applications/Two.app'
refused "KeyVault's domain in the table" "as a group: io.github.sevmorris.KeyVault" "$good" \
  $'io.github.sevmorris.KeyVault\tKeyVault.plist\t/Applications/KeyVault.app\tKeyVault'
refused "a file listed two times in the table" "lists the file One.plist two times" "$good" \
  $'com.example.Two\tOne.plist\t/Applications/Two.app\tTwo'
refused "a file path out of ~/.mrk/preferences" "not the name of a plist" $'com.example.Two\t../Two.plist\t/Applications/Two.app\tTwo'
refused "no table" "Cannot read"

# ── 15c. PREFS_KEEP: only the settings of Big Louie Browser ──────────────────

# A rule for a file the table does not list is dead, and a renamed file would
# lose its rules and be saved whole, the names of sites included.
keep_files=$(sed -n '/^PREFS_KEEP=(/,/^)/p' "$REPO_ROOT/scripts/snapshot-prefs" \
  | grep -oE "'[A-Za-z0-9._-]+\.plist\|" | tr -d "'|" | sort -u)
orphans=$(comm -23 <(printf '%s\n' "$keep_files") <(cut -f2 <<<"$entries" | sort -u) | tr '\n' ' ')
if grep -qxF BigLouieBrowser.plist <<<"$keep_files" && [[ -z "$orphans" ]]; then
  pass "every PREFS_KEEP rule names a file of config/app-prefs.tsv, BigLouieBrowser.plist among them"
else
  fail "PREFS_KEEP names plists config/app-prefs.tsv does not list: ${orphans:-(no rule for BigLouieBrowser.plist)}"
fi

BROWSER=com.sevmorris.scwegbrowser
mkdir -p "$W/Apps/Big Louie Browser.app"
printf '%s\tBigLouieBrowser.plist\t%s\tBig Louie Browser\n' "$BROWSER" "$W/Apps/Big Louie Browser.app" \
  > "$C/config/app-prefs.tsv"
# browser WORD — write the browser's domain: "settings", or "none", which holds
# nothing to keep
browser() {
  python3 - "$D/$BROWSER.plist" "$1" <<'PY'
import plistlib, sys
drop = {
    "preferences.appearance.website-page-zoom": {"secret-site.example": 1.5},
    "com.duckduckgo.passwordmanager.do-not-prompt-domains": ["secret-site.example"],
    "com.duckduckgo.fireproofing.allowedDomains": ["secret-site.example"],
    "com.duckduckgo.contentblocker.unprotectedDomains": ["secret-site.example"],
    "preferences.autoplay.seeded-domains": ["secret-site.example"],
    "scweg.searchPageNoAIDefaultsApplied": True,
    "preferences.custom-last-used-download-location": "file:///secret-site.example/",
    "a.key.no.rule.names": "secret-site.example"}
keep = {
    "preferences.tabs.new-tab-position": "atEnd", "preferences_youtube-ad-blocking_enabled": True,
    "aichat.showSearchAndDuckAIToggle": False, "pinning.pinned-views": ["autofill", "homeButton"],
    "com.duckduckgo.bookmarks.sort.mode": b'{"manual":{}}', "pinned.tabs.migrated": True,
    "spelling.check.enabled.once": True, "WebContinuousSpellCheckingEnabled": False}
if sys.argv[2] == "settings":
    drop.update(keep)
with open(sys.argv[1], "wb") as f:
    plistlib.dump(drop, f)
PY
}
copy_snap() { "${ENV[@]}" "$C/scripts/snapshot-prefs" "$@" > "$W/out" 2>&1; RC=$?; }
want_keys="WebContinuousSpellCheckingEnabled aichat.showSearchAndDuckAIToggle com.duckduckgo.bookmarks.sort.mode pinned.tabs.migrated pinning.pinned-views preferences.tabs.new-tab-position preferences_youtube-ad-blocking_enabled spelling.check.enabled.once"
saved_keys() {
  "$REAL_GIT" -C "$ORIGIN" show HEAD:BigLouieBrowser.plist \
    | python3 -c 'import plistlib,sys; print(*sorted(plistlib.loads(sys.stdin.buffer.read())))'
}
browser settings
copy_snap
if (( RC == 0 )) && [[ "$(saved_keys)" == "$want_keys" ]] && clean \
   && ! grep -rqF secret-site.example "$P" --exclude-dir=.git; then
  pass "Big Louie Browser: its settings are saved, and no site, mark or unknown key"
else
  fail "Big Louie Browser: rc $RC, saved $(saved_keys)"; show
fi
n_pushed=$(pushed)
browser none
copy_snap
if (( RC == 0 )) && [[ "$(pushed)" == "$n_pushed" && "$(saved_keys)" == "$want_keys" ]] && clean \
   && grep -q 'no settings here yet' "$W/out"; then
  pass "Big Louie Browser with none of its settings set: skipped, and the saved copy kept"
else
  fail "Big Louie Browser with no settings: rc $RC, saved $(saved_keys)"; show
fi
echo "not a plist" > "$D/$BROWSER.plist"
copy_snap --check
if (( RC == 0 )) && grep -qx $'BigLouieBrowser.plist\t\tunread' "$W/out" && [[ "$(pushed)" == "$n_pushed" ]] && clean; then
  pass "Big Louie Browser with an export that cannot be read: unread, and the saved copy kept"
else
  fail "Big Louie Browser with an export that cannot be read: rc $RC"; show
fi
rm -f "$D/$BROWSER.plist"

# ── 15b. An app that cannot be read: unread, and its saved copy kept ─────────

# Until 2026-10-28 --check exited 0 with no line for an app whose export failed,
# or whose container macOS refused, and the second said "no preferences here
# yet". So mrk-status and Dipstick read "nothing new" (audit 22, Z-1).
fixtures light b 20 0
snap
n_pushed=$(pushed)
before=$(fingerprint)
printf '%s\n' io.github.sevmorris.Alpha > "$W/fail-export"
fixtures dark c 20 0
check
if (( RC == 0 )) && [[ "$(cat "$W/check")" == "$(lines "$P_B"$'\t'mode$'\t'changed "$P_A"$'\t'$'\t'unread)" ]] \
   && [[ "$(pushed)" == "$n_pushed" && "$(fingerprint)" == "$before" ]] \
   && grep -q 'failed to export io.github.sevmorris.Alpha' "$W/check.err"; then
  pass "--check with an export that fails: that file unread, after the changes it could read; exit 0; nothing written"
else
  fail "--check with an export that fails: rc $RC"; show_check
fi
snap
if (( RC == 0 )) && [[ "$(last_files)" == "$P_B" && "$(pushed_value io.github.sevmorris.Alpha.plist theme)" == light ]] \
   && clean; then
  pass "a run with an export that fails commits the rest, and keeps the saved copy of that one"
else
  fail "a run with an export that fails: rc $RC, last commit: $(last_files | tr '\n' ' '), Alpha's theme $(pushed_value io.github.sevmorris.Alpha.plist theme)"; show
fi
rm -f "$W/fail-export"

mkdir -p "$H/Library/Containers/io.github.sevmorris.Beta/Data/Library/Preferences"
printf '%s\n' io.github.sevmorris.Beta > "$W/deny"
before=$(fingerprint)
fixtures light b 20 0
check
# Beta's mode differs from the saved copy, and Alpha is as saved.
if (( RC == 0 )) && [[ "$(cat "$W/check")" == "$(lines "$P_B"$'\t'$'\t'unread)" ]] \
   && [[ "$(fingerprint)" == "$before" ]] \
   && grep -q "macOS does not let this process read io.github.sevmorris.Beta's preferences" "$W/check.err" \
   && grep -q 'permission to get the data of other apps' "$W/check.err"; then
  pass "--check with a container macOS refuses: that file unread, and stderr says why; exit 0; nothing written"
else
  fail "--check with a container macOS refuses: rc $RC"; show_check
fi
rm -f "$W/deny"
rm -rf "$H/Library/Containers"

# ── 16. defaults was only ever asked to read, and never about KeyVault ───────

if grep -q . < <(grep -vE '^(read|export|domains)( |$)' "$W/calls"); then
  fail "defaults was asked for more than read, export and domains:"; sed 's/^/    /' "$W/calls"
else
  pass "defaults was asked for read, export and domains, nothing else"
fi
kv_added=$("$REAL_GIT" -C "$ORIGIN" log --all --diff-filter=A --format=%s -- sevmorris-apps/io.github.sevmorris.KeyVault.plist)
if grep -q 'io.github.sevmorris.KeyVault' "$W/calls"; then
  fail "defaults was asked about KeyVault's domain:"; grep KeyVault "$W/calls" | sed 's/^/    /'
elif [[ "$kv_added" != "a KeyVault copy, as the group export saved one" ]]; then
  fail "a KeyVault plist was added by: $(tr '\n' ';' <<<"$kv_added")"
else
  pass "KeyVault's domain was never read or exported, and only the test ever committed a copy"
fi

# Every line that a --check above wrote has the fields and the words that
# scripts/mrk-contract names for snapshot-prefs, no more: a word added here and
# not there fails (audit 22, O-2).
if "$REPO_ROOT/tests/lib/contract-lines" scripts/snapshot-prefs < "$W/contract.lines"; then
  pass "--check: each line of every run has the fields and words that mrk-contract names, unread included"
else
  fail "--check: lines that mrk-contract does not describe (above)"
fi

if (( fails )); then
  err "$fails snapshot-prefs check(s) failed"
  exit 1
fi
ok "snapshot-prefs checks passed"
