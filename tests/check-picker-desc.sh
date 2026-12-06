#!/usr/bin/env bash
# check-picker-desc.sh — prove that a package added or removed outside sync
# leaves check-picker-desc passing once mrk-push or pushall has committed it.
#
# sync writes a package's mrk-picker description as it adds the package, and
# deletes it as it prunes. Dipstick's Homebrew window removes and moves Brewfile
# lines itself, Barkeep before 1.15 added them too, and a hand edit does either;
# none of them writes a description. Until 2026-09-27 every Barkeep add turned
# CI red until someone described the package by hand. The window runs --fix
# after each edit of its own, but a hand edit or an older Barkeep does not. check-picker-desc --fix now describes it in
# Homebrew's words and deletes the orphans, and mrk-push and pushall run it
# whenever the check fails, before they commit.
#
# Everything runs against copies of this repository's Brewfile and description
# table, in throwaway repositories whose pushes go to local bares. brew is a stub named by
# MRK_BREW that answers `brew info --json=v2` from fixtures, and gh a stub that
# refuses to run. Nothing is installed. ci-check runs it.

set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=../scripts/lib.sh
source "$REPO_ROOT/scripts/lib.sh"

fails=0
pass() { ok "$*"; }
fail() { err "$*"; fails=$((fails + 1)); }

for tool in python3 git; do
  command -v "$tool" >/dev/null 2>&1 || { fail "$tool not found"; exit 1; }
done

# The developer's git config sets color.ui=always, which would colour the
# output this test reads, and may sign commits. The sandbox needs neither, and
# must never stop to ask for a password.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_TERMINAL_PROMPT=0

W="$(mktemp -d "${TMPDIR:-/tmp}/check-picker-desc.XXXXXX")"
trap 'rm -rf "$W"' EXIT
BREW_FIXTURES="$W/fixtures"
mkdir -p "$W/stubs" "$BREW_FIXTURES/info"

# ── Stubs and fixtures ───────────────────────────────────────────────────────

cat > "$W/stubs/brew" <<'EOF'
#!/bin/bash
# `brew info --json=v2 --formula|--cask NAME`, from $BREW_FIXTURES/info/NAME.json.
[[ "$1" == shellenv ]] && exit 0
[[ "$1" == info ]] || { echo "brew stub: unexpected: $*" >&2; exit 1; }
f="$BREW_FIXTURES/info/${!#}.json"
if [[ -f "$f" ]]; then cat "$f"; else echo "Error: No available formula or cask with the name \"${!#}\"." >&2; exit 1; fi
EOF
printf '#!/bin/sh\necho "check-picker-desc.sh: gh must not be called" >&2\nexit 97\n' > "$W/stubs/gh"
chmod +x "$W/stubs/brew" "$W/stubs/gh"
# Not FIX: check-picker-desc has a FIX of its own, and would hand the stub that.
export BREW_FIXTURES MRK_BREW="$W/stubs/brew"

python3 - "$BREW_FIXTURES/info" <<'PY'
import json, sys
d = sys.argv[1]
def cask(token, name, desc):
    json.dump({'formulae': [], 'casks': [{'token': token, 'full_token': token, 'name': [name],
               'desc': desc, 'artifacts': [{'app': [name + '.app']}]}]}, open(f'{d}/{token}.json', 'w'))
def formula(name, desc):
    json.dump({'formulae': [{'name': name, 'full_name': name, 'desc': desc}], 'casks': []},
              open(f'{d}/{name}.json', 'w'))
cask('zq-adopted', 'Zq Adopted', 'Menu bar tidier')
cask('zq-studio', 'Zq Studio Pro', 'Edits "quoted" paths like C:\\temp')
cask('zq-nodesc', 'Zq NoDesc', None)
formula('zqtool', 'Zq command-line tool')
PY

# mkrepo DIR — a repository holding copies of what check-picker-desc, mrk-push
# and pushall need, with one commit pushed to DIR.git, its origin.
mkrepo() {
  local d=$1
  mkdir -p "$d/scripts" "$d/bin" "$d/tools/picker"
  cp -p "$REPO_ROOT/scripts/check-picker-desc" "$REPO_ROOT/scripts/lib.sh" "$d/scripts/"
  cp -p "$REPO_ROOT/bin/mrk-push" "$REPO_ROOT/bin/pushall" "$d/bin/"
  cp -p "$REPO_ROOT/Brewfile" "$d/"
  cp -p "$REPO_ROOT/tools/picker/descriptions.tsv" "$d/tools/picker/"
  git init -q --bare -b main "$d.git"
  git init -q -b main "$d"
  git -C "$d" config user.name "check-picker-desc test"
  git -C "$d" config user.email "check-picker-desc-test@example.invalid"
  git -C "$d" add -A
  git -C "$d" commit -qm fixture
  git -C "$d" remote add origin "$d.git"
  git -C "$d" push -q -u origin main 2>/dev/null
}

# barkeep_add DIR KIND NAME SECTION [bare] — what Barkeep's
# BrewfileViewModel.add() wrote before 1.15, and still writes outside mrk mode.
# Dipstick's Homebrew window has no add of its own: it adds through sync --add.
# The line: the canonical line after the last entry of SECTION, or at the end
# under a new `# SECTION` when no entry is in it. "Adopt" adds through the same
# path, under Adopted. A section is named as Barkeep names it: a comment line
# with one `#` dropped, so mrk's `## Casks - Audio` is `# Casks - Audio`. From
# Barkeep 1.13.0 a cask gets `, greedy: true` when most of the Brewfile's casks
# carry it, as every cask in mrk's does; `bare` writes the line 1.12.5 wrote.
barkeep_add() {
  python3 - "$1/Brewfile" "$2" "$3" "$4" "${5:-}" <<'PY'
import re, sys
path, kind, name, section, bare = sys.argv[1:6]
lines = open(path).read().split('\n')
if lines and lines[-1] == '':
    lines.pop()
casks = [l for l in lines if l.strip().startswith('cask "')]
greedy = sum(bool(re.search(r',\s*greedy:\s*true\b', l)) for l in casks)
entry = f'{kind} "{name}"'
if kind == 'cask' and not bare and greedy * 2 > len(casks):
    entry += ', greedy: true'
current, last = None, None
for i, l in enumerate(lines):
    t = l.strip()
    if t.startswith('#'):
        body = t[1:].strip()
        if body and not re.match(r'^(brew|cask|tap|mas)\s+"', body):
            current = body
    elif re.match(r'^(brew|cask|tap)\s+"', t) and current == section:
        last = i
if last is None:
    lines += ['', f'# {section}', entry]
else:
    lines.insert(last + 1, entry)
open(path, 'w').write('\n'.join(lines) + '\n')
PY
}

# barkeep_remove DIR KIND NAME — what "Remove from Brewfile" does in Dipstick's
# Homebrew window (BrewfileViewModel.remove), as in Barkeep before it, and
# "Uninstall and Remove from Brewfile" once brew has uninstalled.
barkeep_remove() {
  python3 - "$1/Brewfile" "$2" "$3" <<'PY'
import sys
path, kind, name = sys.argv[1:4]
lines = open(path).read().split('\n')
open(path, 'w').write('\n'.join(l for l in lines
    if not l.startswith(f'{kind} "{name}"')))
PY
}

# T DIR — DIR's description table.
T() { printf '%s/tools/picker/descriptions.tsv' "$1"; }
# descs FILE — every description in the table, as `name<TAB>description`.
descs() { awk -F'\t' '!/^#/ && NF > 1' "$1"; }
desc_of() { descs "$(T "$2")" | awk -F'\t' -v k="$1" '$1 == k { print $2 }'; }
# in_order DIR — the table's header as this repository has it, then every line
# in byte order of the name, which is the order the writers keep.
in_order() {
  local t; t="$(T "$1")"
  [[ "$(sed -n '/^#/!q;p' "$t")" == "$(sed -n '/^#/!q;p' "$(T "$REPO_ROOT")")" ]] &&
    grep -v '^#' "$t" | LC_ALL=C sort -c 2>/dev/null
}
expect_desc() {  # expect_desc DIR NAME WANT
  local got; got="$(desc_of "$2" "$1")"
  if [[ "$got" == "$3" ]]; then pass "$2 is described as: $3"; else fail "$2 is described as '${got:-nothing}', want '$3'"; fi
}

# A cask to remove: the first one whose name no formula shares, since a shared
# name keeps its description while either entry remains.
GONE="$(python3 - "$REPO_ROOT/Brewfile" <<'PY'
import re, sys
s = open(sys.argv[1]).read()
f = set(re.findall(r'^brew "([^"]+)"', s, re.M))
print(next(c for c in re.findall(r'^cask "([^"]+)"', s, re.M) if c not in f))
PY
)"

# barkeep_session DIR — the edits one sitting makes with no description: adopt
# a cask, add a formula and a cask into the sections the Brewfile already has,
# as an older Barkeep did, and remove a cask, as Dipstick's Homebrew window
# does. zq-studio is added as Barkeep 1.12.5 added it, with no greedy: true,
# since that version is still installed on some Macs.
barkeep_session() {
  barkeep_add "$1" cask zq-adopted Adopted
  barkeep_add "$1" brew zqtool "# CLI Tools - Media"
  barkeep_add "$1" cask zq-studio "# Casks - Audio" bare
  barkeep_remove "$1" cask "$GONE"
}

# ── 1. check-picker-desc and --fix ───────────────────────────────────────────
log "check-picker-desc --fix"

R="$W/repo"
mkrepo "$R"
descs "$(T "$R")" > "$W/before"
barkeep_session "$R"

# The copy of Barkeep's add() is only as good as its likeness: each line in the
# shape and the place Barkeep put it.
section_of() { awk -v want="$1" '/^## /{ s = $0 } $0 == want { print s; exit }' "$R/Brewfile"; }
if grep -qx 'cask "zq-adopted", greedy: true' "$R/Brewfile" && grep -qx 'cask "zq-studio"' "$R/Brewfile" \
   && [[ "$(grep -A1 -x '# Adopted' "$R/Brewfile" | tail -1)" == 'cask "zq-adopted", greedy: true' ]] \
   && [[ "$(section_of 'brew "zqtool"')" == '## CLI Tools - Media' ]] \
   && [[ "$(section_of 'cask "zq-studio"')" == '## Casks - Audio' ]]; then
  pass "the Barkeep edits land as Barkeep writes them: greedy casks, in the sections picked"
else
  fail "the copy of Barkeep's add() wrote:"; grep -nE 'zq-|zqtool|# Adopted' "$R/Brewfile" | sed 's/^/      /' >&2
fi

rc=0; "$R/scripts/check-picker-desc" >"$W/check.log" 2>&1 || rc=$?
if (( rc == 1 )) && grep -qx '  zq-adopted' "$W/check.log" && grep -qx '  zqtool' "$W/check.log" \
   && grep -qx '  zq-studio' "$W/check.log" && grep -qx "  $GONE" "$W/check.log" \
   && grep -q 'check-picker-desc --fix describes the missing' "$W/check.log"; then
  pass "the check fails on Barkeep's edits, names each package, and points at --fix"
else
  fail "the check exited $rc and said:"; sed 's/^/      /' "$W/check.log" >&2
fi
if git -C "$R" diff --quiet -- tools/picker/descriptions.tsv; then
  pass "the check without --fix writes nothing"
else
  fail "the check without --fix changed the description table"
fi

rc=0; "$R/scripts/check-picker-desc" --fix >"$W/fix.log" 2>&1 || rc=$?
if (( rc == 0 )) && grep -q 'OK (' "$W/fix.log"; then
  pass "--fix exits 0 and the check it runs again passes"
else
  fail "--fix exited $rc and said:"; sed 's/^/      /' "$W/fix.log" >&2
fi
expect_desc "$R" zq-adopted "Menu bar tidier"
expect_desc "$R" zqtool     "Zq command-line tool"
expect_desc "$R" zq-studio  'Zq Studio Pro — Edits "quoted" paths like C:\temp'
if [[ -z "$(desc_of "$GONE" "$R")" ]]; then
  pass "the removed cask's description is deleted ($GONE)"
else
  fail "the removed cask's description is still there ($GONE)"
fi

# Every other description is exactly as it was: --fix writes only what is absent.
descs "$(T "$R")" > "$W/after"
changed="$(diff <(awk -F'\t' '$1 != "zq-adopted" && $1 != "zqtool" && $1 != "zq-studio"' "$W/after") \
               <(awk -F'\t' -v gone="$GONE" '$1 != gone' "$W/before") 2>&1)"
if [[ -z "$changed" ]]; then
  pass "no other description changed"
else
  fail "other descriptions changed:"; printf '%s\n' "$changed" | sed 's/^/      /' >&2
fi

# The formula and the casks are placed by one rule, so a writer needs no parser:
# each new line goes before the first name that sorts after it.
if in_order "$R"; then
  pass "the header stays, and every description sits in byte order of its name"
else
  fail "the table's header changed, or its lines are out of order:"
  grep -v '^#' "$(T "$R")" | LC_ALL=C sort -c 2>&1 | sed 's/^/      /' >&2
fi
if [[ -z "$(find "$R/tools/picker" -name '.descriptions.tsv.*')" && "$(/usr/bin/stat -f '%Lp' "$(T "$R")")" == 644 ]]; then
  pass "--fix leaves no temp file beside the table, and the table's mode 644"
else
  fail "--fix left: $(find "$R/tools/picker" -name '.descriptions.tsv.*' | tr '\n' ' '), mode $(/usr/bin/stat -f '%Lp' "$(T "$R")")"
fi
if "$R/scripts/check-picker-desc" >/dev/null 2>&1; then
  pass "check-picker-desc passes after --fix"
else
  fail "check-picker-desc still fails after --fix"
fi

cp "$(T "$R")" "$W/table.fixed"
"$R/scripts/check-picker-desc" --fix >/dev/null 2>&1
if cmp -s "$(T "$R")" "$W/table.fixed"; then
  pass "a second --fix changes nothing"
else
  fail "a second --fix rewrote the description table"
fi

# ── 2. What --fix cannot settle ──────────────────────────────────────────────
log "check-picker-desc --fix: the refusals"

barkeep_add "$R" cask zq-nodesc Adopted
barkeep_add "$R" cask zq-ghost Adopted
rc=0; "$R/scripts/check-picker-desc" --fix >"$W/nodesc.log" 2>&1 || rc=$?
if (( rc == 1 )) && grep -q 'Homebrew has no description for: zq-ghost zq-nodesc' "$W/nodesc.log" \
   && [[ -z "$(desc_of zq-nodesc "$R")$(desc_of zq-ghost "$R")" ]]; then
  pass "a package Homebrew cannot describe is named, left undescribed, and --fix exits 1"
else
  fail "--fix exited $rc on packages Homebrew cannot describe:"; sed 's/^/      /' "$W/nodesc.log" >&2
fi
barkeep_remove "$R" cask zq-nodesc
barkeep_remove "$R" cask zq-ghost

cp "$(T "$R")" "$W/table.keep"
barkeep_add "$R" cask zq-adopted2 Adopted
rc=0; MRK_BREW="$W/stubs/no-such-brew" "$R/scripts/check-picker-desc" --fix >"$W/nobrew.log" 2>&1 || rc=$?
if (( rc == 1 )) && grep -q 'needs Homebrew' "$W/nobrew.log" && cmp -s "$(T "$R")" "$W/table.keep"; then
  pass "--fix without Homebrew exits 1 and writes nothing"
else
  fail "--fix without Homebrew exited $rc:"; sed 's/^/      /' "$W/nobrew.log" >&2
fi
barkeep_remove "$R" cask zq-adopted2

printf 'brew  "zq-spaced"\n' >> "$R/Brewfile"
rc=0; "$R/scripts/check-picker-desc" --fix >"$W/unparsable.log" 2>&1 || rc=$?
if (( rc == 1 )) && grep -q 'mrk cannot parse' "$W/unparsable.log" && cmp -s "$(T "$R")" "$W/table.keep"; then
  pass "--fix refuses a Brewfile line mrk cannot parse, as the check does, and writes nothing"
else
  fail "--fix on an unparsable line exited $rc:"; sed 's/^/      /' "$W/unparsable.log" >&2
fi

sed -i.bak '$d' "$R/Brewfile" && rm -f "$R/Brewfile.bak"

# A table line whose tab an editor turned into spaces reads as a name no
# Brewfile entry uses. --fix would delete it as an orphan and describe the
# package again in Homebrew's words, losing the hand-written description, so
# the check refuses the table first. A name described twice is refused too.
first="$(descs "$W/table.keep" | head -1 | cut -f1)"
awk -F'\t' -v n="$first" 'BEGIN { OFS = "    " } !/^#/ && $1 == n { $1 = $1 } { print }' "$W/table.keep" > "$(T "$R")"
rc=0; "$R/scripts/check-picker-desc" --fix >"$W/spaces.log" 2>&1 || rc=$?
if (( rc == 1 )) && grep -q 'descriptions.tsv cannot be read' "$W/spaces.log" \
   && grep -qF "$first    " "$W/spaces.log" && ! grep -q 'deleted' "$W/spaces.log"; then
  pass "a table line with spaces for its tab is named, and --fix refuses it and deletes nothing"
else
  fail "--fix on a table line with spaces exited $rc:"; sed 's/^/      /' "$W/spaces.log" >&2
fi
{ cat "$W/table.keep"; descs "$W/table.keep" | head -1; } > "$(T "$R")"
rc=0; "$R/scripts/check-picker-desc" >"$W/twice.log" 2>&1 || rc=$?
if (( rc == 1 )) && grep -qF "$first is described twice" "$W/twice.log"; then
  pass "a name described twice is named, and the check exits 1"
else
  fail "the check on a name described twice exited $rc:"; sed 's/^/      /' "$W/twice.log" >&2
fi
# A carriage return, from an editor that writes CRLF line ends: every reader
# kept it in the description until 2026-10-28 (audit 22, Z-6).
awk -v n="$first" '!/^#/ && index($0, n "\t") == 1 { $0 = $0 "\r" } { print }' "$W/table.keep" > "$(T "$R")"
rc=0; "$R/scripts/check-picker-desc" >"$W/cr.log" 2>&1 || rc=$?
if (( rc == 1 )) && grep -q 'it holds a control character, such as a carriage return' "$W/cr.log"; then
  pass "a table line that ends in a carriage return is named, and the check exits 1"
else
  fail "the check on a carriage return exited $rc:"; sed 's/^/      /' "$W/cr.log" >&2
fi
# A table whose last line has no newline: --fix still deletes an orphan.
# Until 2026-10-28 its count of the lines came out one short, so it refused
# every delete, and sync --prune left the description behind (audit 22, Z-9).
{ cat "$W/table.keep"; printf 'zz-orphan\tnothing uses this'; } > "$(T "$R")"
rc=0; "$R/scripts/check-picker-desc" --fix >"$W/nonl.log" 2>&1 || rc=$?
if (( rc == 0 )) && [[ -z "$(desc_of zz-orphan "$R")" ]] && cmp -s "$(T "$R")" "$W/table.keep"; then
  pass "--fix deletes an orphan on the last line of a table with no final newline"
else
  fail "--fix on a table with no final newline exited $rc:"; sed 's/^/      /' "$W/nonl.log" >&2
fi
cp "$W/table.keep" "$(T "$R")"

rc=0; "$R/scripts/check-picker-desc" --fxi >/dev/null 2>&1 || rc=$?
if (( rc == 2 )); then pass "an unknown argument exits 2"; else fail "an unknown argument exited $rc"; fi

# ── 3. mrk-push ──────────────────────────────────────────────────────────────
log "mrk-push after a Barkeep session"

# pushed DIR — a fresh clone of what DIR pushed, with its check run on it.
pushed() {
  rm -rf "$W/clone"
  git clone -q "$1.git" "$W/clone" 2>/dev/null && "$W/clone/scripts/check-picker-desc" >/dev/null 2>&1
}

# mrk_push_repo DIR — mkrepo, with origin named as the GitHub remote mrk-push
# parses and pushing to the bare. Nothing here fetches.
mrk_push_repo() {
  mkrepo "$1"
  git -C "$1" remote set-url origin https://github.com/example/mrk.git
  git -C "$1" remote set-url --push origin "$1.git"
}
# mrk_push DIR LOG ARGS... — run DIR's mrk-push from DIR/tools; echo the status.
mrk_push() {
  local d=$1 log=$2 rc=0; shift 2
  ( cd "$d/tools" && PATH="$W/stubs:$PATH" HOME="$W/home" "$d/bin/mrk-push" "$@" ) >"$log" 2>&1 || rc=$?
  echo "$rc"
}

M="$W/mp"
mrk_push_repo "$M"
barkeep_session "$M"
b="$(git -C "$M.git" rev-parse main)"
rc="$(mrk_push "$M" "$W/mp-dry.log" --dry-run)"
if (( rc == 0 )) && git -C "$M" diff --quiet -- tools/picker/descriptions.tsv && [[ "$(git -C "$M.git" rev-parse main)" == "$b" ]] \
   && grep -q 'A real run runs check-picker-desc --fix' "$W/mp-dry.log"; then
  pass "mrk-push --dry-run reports the missing descriptions and writes nothing"
else
  fail "mrk-push --dry-run exited $rc:"; sed 's/^/      /' "$W/mp-dry.log" >&2
fi

rc="$(mrk_push "$M" "$W/mp.log" "Barkeep edits")"
files="$(git -C "$M.git" show --name-only --format= main | sort | tr '\n' ' ')"
if (( rc == 0 )) && [[ "$files" == "Brewfile tools/picker/descriptions.tsv " ]]; then
  pass "mrk-push commits the descriptions with the Brewfile"
else
  fail "mrk-push exited $rc and committed: $files"; sed 's/^/      /' "$W/mp.log" >&2
fi
if pushed "$M"; then
  pass "check-picker-desc passes on what mrk-push pushed"
else
  fail "check-picker-desc fails on what mrk-push pushed"
fi

# The session committed with a plain `git commit` before the push. The
# Brewfile no longer differs from HEAD, which is the trigger the first version
# had, so it pushed the gap to GitHub.
M="$W/mp-committed"
mrk_push_repo "$M"
barkeep_session "$M"
git -C "$M" commit -qam "Barkeep edits, committed by hand"
rc="$(mrk_push "$M" "$W/mp-committed.log" "describe")"
files="$(git -C "$M.git" show --name-only --format= main | sort | tr '\n' ' ')"
if (( rc == 0 )) && [[ "$files" == "tools/picker/descriptions.tsv " ]] && pushed "$M"; then
  pass "a Brewfile committed without its descriptions gets them on the next mrk-push"
else
  fail "mrk-push after a hand commit exited $rc, committed: $files"; sed 's/^/      /' "$W/mp-committed.log" >&2
fi

# Descriptions already in step: the check runs, says nothing, and the table
# stays out of the commit.
M="$W/mp-quiet"
mrk_push_repo "$M"
printf '# a comment\n' >> "$M/Brewfile"
rc="$(mrk_push "$M" "$W/mp-quiet.log" "comment")"
files="$(git -C "$M.git" show --name-only --format= main | sort | tr '\n' ' ')"
if (( rc == 0 )) && [[ "$files" == "Brewfile " ]] && ! grep -qE 'check-picker-desc:|--fix' "$W/mp-quiet.log"; then
  pass "a push with the descriptions in step says nothing about them and leaves the table alone"
else
  fail "mrk-push with descriptions in step exited $rc, committed: $files"; sed 's/^/      /' "$W/mp-quiet.log" >&2
fi

# ── 4. pushall ───────────────────────────────────────────────────────────────
# pushall sweeps the mrk it lives in, so this copy of it sweeps this repository.
# An empty ~/Projects in a throwaway HOME leaves mrk the only thing it touches.
log "pushall after a Barkeep session"

P="$W/pa"
mkrepo "$P"
mkdir -p "$W/pa-home/Projects"
barkeep_session "$P"
rc=0; PATH="$W/stubs:$PATH" HOME="$W/pa-home" "$P/bin/pushall" >"$W/pa.log" 2>&1 || rc=$?
files="$(git -C "$P.git" show --name-only --format= main | sort | tr '\n' ' ')"
if (( rc == 0 )) && [[ "$files" == "Brewfile tools/picker/descriptions.tsv " ]]; then
  pass "pushall commits mrk's descriptions with its Brewfile"
else
  fail "pushall exited $rc and committed: $files"; sed 's/^/      /' "$W/pa.log" >&2
fi
if pushed "$P"; then
  pass "check-picker-desc passes on what pushall pushed"
else
  fail "check-picker-desc fails on what pushall pushed"
fi

# Committed by hand, so the tree is clean: pushall used to test for changes
# before anything else and would have pushed the commit as it stood.
P="$W/pa-committed"
mkrepo "$P"
barkeep_session "$P"
git -C "$P" commit -qam "Barkeep edits, committed by hand"
rc=0; PATH="$W/stubs:$PATH" HOME="$W/pa-home" "$P/bin/pushall" >"$W/pa-committed.log" 2>&1 || rc=$?
files="$(git -C "$P.git" show --name-only --format= main | sort | tr '\n' ' ')"
if (( rc == 0 )) && [[ "$files" == "tools/picker/descriptions.tsv " ]] && pushed "$P"; then
  pass "a clean mrk whose Brewfile was committed without descriptions gets them from pushall"
else
  fail "pushall after a hand commit exited $rc, committed: $files"; sed 's/^/      /' "$W/pa-committed.log" >&2
fi

if grep -q 'gh must not be called' "$W"/*.log; then
  fail "gh was called — the sandbox leaked"
fi

printf '\n' >&2
if (( fails > 0 )); then
  err "check-picker-desc: $fails check(s) failed"
  exit 1
fi
ok "check-picker-desc: all checks passed"
