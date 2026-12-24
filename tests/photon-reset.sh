#!/usr/bin/env bash
# photon-reset.sh — hold photon-reset to the macOS builds that Photon's model
# database names. Audit 26, DD-7.
#
# Photon keeps the database in WAL mode. Until 2026-12-24 photon-reset read it
# with immutable=1 alone, which ignores the -wal file, so a build whose models
# had just been prepared could be reported as having none.
#
# The databases are made here with sqlite3, and copied while a connection is
# open, so that the newest row is in the -wal file alone, as Photon can leave
# it. pgrep, sw_vers and Photon's helper are stubs: nothing looks for Photon or
# runs it. Each case runs under /bin/bash and under the bash running this file.
# ci-check runs it.

set -uo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

if [[ "${1:-}" != --inner ]]; then
  run_under() {
    # shellcheck disable=SC2016  # expanded by the inner bash, not this one
    printf '  under bash %s\n' "$("$1" -c 'echo "${BASH_VERSION%%(*}"')"
    "$1" "${BASH_SOURCE[0]}" --inner "$1"
  }
  rc=0
  run_under /bin/bash || rc=1
  if [[ ! "$BASH" -ef /bin/bash ]]; then run_under "$BASH" || rc=1; fi
  exit "$rc"
fi
BASH_UNDER_TEST="$2"

failures=0
pass() { printf '  \033[32m✓\033[0m %s\n' "$1"; }
fail() { printf '  \033[31m✗\033[0m %s\n' "$1"; failures=$(( failures + 1 )); }

W="$(mktemp -d "${TMPDIR:-/tmp}/photon-reset.XXXXXX")"
trap 'rm -rf "$W"' EXIT
mkdir -p "$W/bin" "$W/home" "$W/live" "$W/wal" "$W/main only"

# ── Stubs ────────────────────────────────────────────────────────────────────

cat > "$W/bin/pgrep" <<'STUB'
#!/bin/sh
exit "${PHOTON_CLOSED:-1}"
STUB
cat > "$W/bin/sw_vers" <<'STUB'
#!/bin/sh
case "$1" in -buildVersion) echo "$TEST_BUILD" ;; *) echo 27.3 ;; esac
STUB
cat > "$W/bin/helper" <<'STUB'
#!/bin/sh
echo "$*" >> "$HELPER_LOG"
exit "${HELPER_RC:-0}"
STUB
chmod +x "$W/bin"/*

# ── Databases ────────────────────────────────────────────────────────────────

# Build 27A1 is in the main file, and 27C2 in the -wal file alone.
row() { printf "INSERT INTO prepared_artifacts VALUES ('{\"environment\":{\"runtimeVersion\":\"coreml;os-build:%s\"}}');" "$1"; }
/usr/bin/sqlite3 "$W/live/db" >/dev/null <<SQL
PRAGMA journal_mode=WAL;
PRAGMA wal_autocheckpoint=0;
CREATE TABLE prepared_artifacts (serialized TEXT);
$(row 27A1)
PRAGMA wal_checkpoint(TRUNCATE);
$(row 27C2)
.shell cp "$W/live/db" "$W/live/db-wal" "$W/live/db-shm" "$W/wal/"
.shell cp "$W/live/db" "$W/main only/db"
SQL
if [[ ! -s "$W/wal/db-wal" || ! -s "$W/main only/db" ]] || grep -q 27C2 "$W/wal/db"; then
  fail "could not make a database whose newest row is in the -wal file alone"
  exit 1
fi

# run DB BUILD [VAR=VALUE...] — photon-reset's output in $out, its status in $rc
run() {
  local db="$1" build="$2"; shift 2
  : > "$W/helper.log"
  out=$(env -i HOME="$W/home" PATH="$W/bin:/usr/bin:/bin" HELPER_LOG="$W/helper.log" \
    TEST_BUILD="$build" PHOTON_INFERENCE="$W/bin/helper" PHOTON_MODEL_DB="$db" "$@" \
    "$BASH_UNDER_TEST" "$REPO_ROOT/bin/photon-reset" 2>&1)
  rc=$?
}

# ── Cases ────────────────────────────────────────────────────────────────────

before=$(cat "$W/wal/db" "$W/wal/db-wal" | cksum)
run "$W/wal/db" 27C2
if (( rc == 0 )) && [[ "$out" == *"✓ Models are prepared for build 27C2"* && "$out" != *⚠* ]]; then
  pass "a build that is in the -wal file alone is found"
else
  fail "a build that is in the -wal file alone is not found (exit $rc): $out"
fi
if [[ "$(cat "$W/wal/db" "$W/wal/db-wal" | cksum)" == "$before" ]]; then
  pass "the database and its -wal file are not changed"
else
  fail "photon-reset changed the database or its -wal file"
fi

run "$W/main only/db" 27A1
if (( rc == 0 )) && [[ "$out" == *"✓ Models are prepared for build 27A1"* ]]; then
  pass "a database with no -wal file is read, from a path with a space"
else
  fail "a database with no -wal file is not read (exit $rc): $out"
fi

run "$W/wal/db" 28A9
if (( rc == 0 )) && [[ "$out" == *"names no models for build 28A9 (it names: 27A1 27C2)"* ]]; then
  pass "a build with no models gets the warning, with the builds that have them"
else
  fail "wrong report for a build with no models (exit $rc): $out"
fi

run "$W/none" 27C2
if (( rc == 0 )) && [[ "$out" != *✓* && "$out" != *⚠* ]] && grep -qx -- --prepare-installed-models "$W/helper.log"; then
  pass "with no database the helper runs, and nothing is reported"
else
  fail "wrong result with no database (exit $rc): $out"
fi

run "$W/wal/db" 27C2 HELPER_RC=3
if (( rc == 1 )) && [[ "$out" == *"the helper failed"* && "$out" != *✓* ]]; then
  pass "a helper that fails is exit 1, with no report"
else
  fail "a helper that fails gave exit $rc: $out"
fi

run "$W/wal/db" 27C2 PHOTON_CLOSED=0
if (( rc == 1 )) && [[ "$out" == *"Photon is open"* && ! -s "$W/helper.log" ]]; then
  pass "with Photon open the helper does not run"
else
  fail "with Photon open: exit $rc: $out"
fi

if (( failures > 0 )); then
  printf '\n%d check(s) failed\n' "$failures"
  exit 1
fi
