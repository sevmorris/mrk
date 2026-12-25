#!/usr/bin/env bash
# rx-update-check.sh — hold rx-update-check to when it notifies, and to what
# --status leaves alone. Audit 26, DD-9.
#
# Before it came into mrk, --status marked an update as notified without
# sending the notification, so a look by hand kept the daily run quiet about
# that update for a week.
#
# curl and osascript are stubs, RX is a folder with an Info.plist, and HOME is
# a throwaway one: nothing goes to iZotope and nothing shows on the screen. The
# last case runs the command of the LaunchAgent's own plist. Each case runs
# under /bin/bash and under the bash running this file. ci-check runs it.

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
fail() { printf '  \033[31m✗\033[0m %s\n' "$1"; printf '%s\n' "${OUT:-}" | sed 's/^/      /'; failures=$(( failures + 1 )); }

W="$(mktemp -d "${TMPDIR:-/tmp}/rx-update-check.XXXXXX")"
trap 'rm -rf "$W"' EXIT
mkdir -p "$W/stub" "$W/apps" "$W/no apps"
SCRIPT="$REPO_ROOT/bin/rx-update-check"

# ── Stubs ────────────────────────────────────────────────────────────────────

cat > "$W/stub/curl" <<'STUB'
#!/bin/sh
[ "${PAGE_RC:-0}" = 0 ] || exit "$PAGE_RC"
while [ $# -gt 0 ]; do [ "$1" = -o ] && out=$2; shift; done
cp "$PAGE" "$out"
printf '%s' "${PAGE_CODE:-200}"
STUB
cat > "$W/stub/osascript" <<'STUB'
#!/bin/sh
cat > /dev/null
echo "$2" >> "$NOTES"
STUB
chmod +x "$W/stub"/*
export RX_UPDATE_CURL="$W/stub/curl" RX_UPDATE_OSASCRIPT="$W/stub/osascript"
export RX_UPDATE_APPS_DIR="$W/apps" NOTES="$W/notes" PAGE="$W/page"

# rx N VERSION — RX N at VERSION, in the applications folder.
rx() {
  local c="$W/apps/iZotope RX $1 Audio Editor.app/Contents"
  mkdir -p "$c"
  /usr/bin/plutil -create xml1 "$c/Info.plist"
  /usr/bin/plutil -insert CFBundleShortVersionString -string "$2" "$c/Info.plist"
}
# page N VERSION... — a downloads page that lists RX N at VERSION, and so on.
page() {
  : > "$PAGE"
  while [[ $# -gt 0 ]]; do
    printf '<h3 class="product-downloads__title">RX %s Advanced</h3>\n<p>Latest update: %s</p>\n' "$1" "$2" >> "$PAGE"
    shift 2
  done
}
fresh() { rm -rf "${W:?}/home"; mkdir -p "$W/home/bin" "$W/home/Library/Logs"; : > "$NOTES"; }
STATE="$W/home/Library/Application Support/rx-update-check"
run() { OUT=$(HOME="$W/home" "$BASH_UNDER_TEST" "$SCRIPT" "$@" 2>&1); RC=$?; }
notes() { paste -sd'|' - < "$NOTES"; }

# ── Cases ────────────────────────────────────────────────────────────────────

rx 11 11.9.9
rx 12 12.9.1

fresh; page 12 12.9.1 11 11.9.9
run
if [[ $RC == 0 && -z "$(notes)" && "$OUT" == *"Installed: 12.9.1"* ]]; then
  pass "the newest RX in Applications is current: no notification"
else fail "a current RX: exit $RC, notified: $(notes)"; fi

fresh; page 12 12.10.0 11 11.9.9
run; run
if [[ $RC == 0 && "$(notes)" == "iZotope RX 12.10.0 is available" ]]; then
  pass "12.10.0 is newer than 12.9.1, and two runs notify once"
else fail "a newer build: exit $RC, notified: $(notes)"; fi

/usr/bin/touch -t 202001010000 "$STATE/notified-12.10.0"
run
if [[ "$(notes)" == "iZotope RX 12.10.0 is available|iZotope RX 12.10.0 is available" ]]; then
  pass "it notifies again when the last notification is old"
else fail "an old notification: notified: $(notes)"; fi

fresh; page 13 13.0.0 12 12.9.1
run
if [[ "$(notes)" == "iZotope RX 13 is out" ]]; then
  pass "a new major version has its own notification"
else fail "a new major version: notified: $(notes)"; fi

fresh; page 12 12.10.0
run --status
kept=$(notes)
if [[ $RC == 0 && -z "$kept" && ! -e "$STATE" && "$OUT" == *"Update available: you have 12.9.1"* ]]; then
  pass "--status names the update, notifies nobody and records nothing"
else fail "--status: exit $RC, notified: $kept, state: $(ls "$STATE" 2>/dev/null)"; fi
run
if [[ "$(notes)" == "iZotope RX 12.10.0 is available" ]]; then
  pass "the daily run after --status still notifies"
else fail "the run after --status: notified: $(notes)"; fi

fresh
PAGE_CODE=403 run; PAGE_CODE=403 run; two=$(notes); PAGE_CODE=403 run --status; PAGE_CODE=403 run
if [[ $RC == 0 && -z "$two" && "$(notes)" == "RX update check is being blocked" && "$(cat "$STATE/blocked-count")" == 3 ]]; then
  pass "the third refusal in a row notifies, and --status does not count as one"
else fail "refusals: after two: $two, then: $(notes)"; fi
run
if [[ ! -e "$STATE/blocked-count" ]]; then
  pass "a page that answers starts the count again"
else fail "the count stayed after a good page"; fi

fresh; echo '<html>new layout</html>' > "$PAGE"
run
if [[ $RC == 1 && "$(notes)" == "RX update check needs attention" ]]; then
  pass "a page with no RX versions notifies, and exits 1"
else fail "a page with no versions: exit $RC, notified: $(notes)"; fi

fresh; page 12 12.10.0
PAGE_RC=6 run
if [[ $RC == 0 && -z "$(notes)" && "$OUT" == *"Could not reach"* ]]; then
  pass "no network is not a failure"
else fail "no network: exit $RC, notified: $(notes)"; fi

fresh
RX_UPDATE_APPS_DIR="$W/no apps" run
if [[ $RC == 0 && -z "$(notes)" && "$OUT" == *"nothing to check"* ]]; then
  pass "a Mac without RX has nothing to check"
else fail "no RX: exit $RC, notified: $(notes)"; fi

fresh; run --stauts
if [[ $RC == 2 && ! -e "$STATE" ]]; then pass "an unknown argument exits 2"; else fail "an unknown argument: exit $RC"; fi
run --status extra
if [[ $RC == 2 ]]; then pass "so does a second argument"; else fail "a second argument: exit $RC"; fi

# The agent's own command, from its plist, with ~/bin linked as setup links it.
fresh; page 12 12.10.0
ln -s "$SCRIPT" "$W/home/bin/rx-update-check"
job=$(/usr/bin/plutil -extract ProgramArguments.2 raw "$REPO_ROOT/assets/launchagents/local.rx-update-check.plist")
OUT=$(HOME="$W/home" /bin/bash -c "$job" 2>&1)
if [[ -z "$OUT" && "$(notes)" == "iZotope RX 12.10.0 is available" ]] \
    && grep -q "Installed: 12.9.1" "$W/home/Library/Logs/rx-update-check.log"; then
  pass "the LaunchAgent's command runs it from ~/bin and writes the log"
else fail "the LaunchAgent's command: notified: $(notes)"; fi

[[ $failures == 0 ]]
