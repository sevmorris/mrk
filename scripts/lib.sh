#!/usr/bin/env bash
# lib.sh — shared helpers for mrk scripts
# Source this file; do not execute directly.
# Scope: the scripts in scripts/, and each bin/ tool that needs a function from
# here. A bin/ tool that also sources bin/lib/common.sh sources this file first:
# both define ok, warn, err and info, and the tool prints with common.sh's.
# A function here that such a tool calls then prints with common.sh's too. One
# whose lines must stay together on one stream prints with printf, as
# topgrade_verdict does.

# Guard against multiple sourcing
[[ -n "${_LIB_SH_LOADED:-}" ]] && return 0
_LIB_SH_LOADED=1

# Constants
STATE_DIR="$HOME/.mrk"
LOGFILE="$STATE_DIR/install.log"
LOG_MAX_SIZE=10485760  # 10MB
# The private repository of the preferences snapshot. snapshot-prefs pushes to
# it, and pull-prefs clones it (Phase 3 and make pull-prefs). A fork sets its own
# repository here: this is the only default. The environment can override it.
: "${PREFS_REPO:=git@github.com:sevmorris/mrk-prefs.git}"

# Colors (disabled if not a terminal)
if [[ -t 2 ]]; then
  _R=$'\033[0m'        # Reset
  _B=$'\033[1m'        # Bold
  _D=$'\033[2m'        # Dim
  _RED=$'\033[31m'     # Red
  _GRN=$'\033[32m'     # Green
  _YLW=$'\033[33m'     # Yellow
  _BLU=$'\033[34m'     # Blue
  _CYN=$'\033[36m'     # Cyan
else
  _R='' _B='' _D='' _RED='' _GRN='' _YLW='' _BLU='' _CYN=''
fi

# Logging helpers
log()     { printf '%s  ▸%s %s\n' "$_CYN" "$_R" "$*" >&2; }
ok()      { printf '%s  ✓%s %s\n' "$_GRN" "$_R" "$*" >&2; }
warn()    { printf '%s  ⚠%s %s\n' "$_YLW" "$_R" "$*" >&2; }
err()     { printf '%s  ✗%s %s\n' "$_RED" "$_R" "$*" >&2; }
info()    { printf '    %s\n' "$*" >&2; }
dry()     { if (( DRY_RUN )); then printf '%s  ◦%s %s\n' "$_BLU" "$_R" "$*" >&2; else log "$@"; fi; }
logskip() { printf '%s  · %s (%s)%s\n' "$_YLW" "$1" "$2" "$_R" >&2; }
section() { printf '\n%s%s══ %s%s\n\n' "$_B" "$_BLU" "$*" "$_R" >&2; }

# Prompt for confirmation. The ">" marker is a leftover of the adventure mode
# removed in 2026-08; it stayed because it reads well and is already familiar.
# Proceeds on anything except an explicit quit (quit/exit/q/n/no).
# Skipped if not a TTY or NONINTERACTIVE=1.
#
# The hint is not decoration. A bare ">" carries no indication that anything is
# wanted, and the first thing it guards in hardening.sh is an edit to
# /etc/pam.d/sudo — where a prompt that reads as a hang is the worst outcome.
# The marker stays; it just says what it wants now.
confirm() {
  if [[ ! -t 0 ]] || (( ${NONINTERACTIVE:-0} )); then return 0; fi
  printf '\n%s>%s %s[Enter to continue · q to quit]%s ' "$_B" "$_R" "$_D" "$_R" >&2
  local _ans
  read -r _ans </dev/tty
  # tr rather than ${_ans,,}: this library is sourced by scripts that carry no
  # bash-4 re-exec guard, and ${x,,} is a runtime "bad substitution" under the
  # bash 3.2 macOS ships — which neither shellcheck nor `bash -n` reports.
  _ans=$(printf '%s' "$_ans" | tr '[:upper:]' '[:lower:]')
  [[ ! "$_ans" =~ ^(quit|exit|q|n|no)$ ]]
}

# mrk_help_guard USAGE "$@" — the -h/--help contract for a command that takes
# no options of its own.
#
# Prints USAGE and exits 0 for -h or --help. Prints USAGE to stderr and exits 2
# for any other argument.
#
# The second half is the point, and it is why this is a guard rather than a
# usage() function. A script with no option parser does not *ignore* a flag it
# does not recognise — it runs, with the flag silently discarded. That is how
# `mrk-push --help` committed and pushed uncommitted work in 2026-09: it was
# invoked as a harmless help probe and there was nothing there to refuse it.
# Six commands in this repo had the same shape, two of them destructive
# (uninstall unlinks ~/bin before its only prompt; post-install runs in full).
# Refusing the unknown argument closes it for every typo, not just for --help.
#
# Call it before anything that touches the system, and before any TTY check, so
# that help still works when stdin is not a terminal.
mrk_help_guard() {
  local usage=$1; shift
  local arg
  for arg in "$@"; do
    case "$arg" in
      -h|--help)
        printf '%s\n' "$usage"
        exit 0
        ;;
      *)
        printf '%s\n' "$usage" >&2
        printf '\nunknown argument: %s\n' "$arg" >&2
        exit 2
        ;;
    esac
  done
}

# init_rollback PATH — make sure PATH is a usable rollback script, without ever
# discarding undo history.
#
# The check this replaces truncated the file whenever it did not contain a line
# matching exactly `#!/usr/bin/env bash`. That is the right question asked in a
# way that fails destructively, and it was tested to fail: a shebang retyped as
# `#!/bin/bash`, or one carrying a trailing space, silently emptied a rollback
# holding real entries. Neither is reachable through mrk's own history — it has
# only ever written one shebang — but this file is the undo button for
# system-wide settings, the one artifact whose loss cannot be recovered, and it
# lives in the user's home directory where it can be opened and edited.
#
# Two changes. The test is now "does line 1 begin with #!", which accepts any
# shebang and tolerates trailing whitespace; and reading only line 1 also stops
# a file being accepted because the string appears somewhere in the middle,
# which the whole-file grep did. And a file that still fails is moved aside
# rather than overwritten, so nothing is ever silently lost.
init_rollback() {
  local rb="$1" aside

  # Create the directory. Both original callers happened to `mkdir -p` their
  # state dir first, so this helper never needed it and never had it — until a
  # third caller did not, and the redirect below failed with "No such file or
  # directory". `make dock` as the first mrk command on a fresh machine reaches
  # exactly that state. Producing a usable rollback file is this function's job,
  # and that includes somewhere to put it.
  mkdir -p "$(dirname "$rb")" || { err "cannot create $(dirname "$rb")"; return 1; }

  if [[ -f "$rb" ]]; then
    if head -1 "$rb" 2>/dev/null | grep -q '^#!'; then
      chmod +x "$rb" 2>/dev/null || true
      return 0
    fi
    if [[ -s "$rb" ]]; then
      aside="${rb}.unrecognised-$(date +%Y%m%d%H%M%S)"
      if mv "$rb" "$aside"; then
        warn "rollback file had no shebang on line 1 — kept the old one at $aside"
      else
        err "refusing to overwrite $rb: it has content and could not be moved aside"
        return 1
      fi
    fi
  fi

  printf '#!/usr/bin/env bash\n' > "$rb" || { err "cannot initialise rollback script: $rb"; return 1; }
  chmod +x "$rb" || { err "cannot set executable on rollback script: $rb"; return 1; }
  return 0
}

# Where Homebrew's brew is, or will be once installed: /opt/homebrew on Apple
# silicon, /usr/local on Intel. MRK_BREW names one other path instead, so a test
# can run a phase on a Mac that has Homebrew as though it had none, or had it
# somewhere else. scripts/sync takes MRK_BREW the same way.
if [[ -n "${MRK_BREW:-}" ]]; then
  BREW_PATHS=("$MRK_BREW")
else
  BREW_PATHS=(/opt/homebrew/bin/brew /usr/local/bin/brew)
fi

# homebrew_on_path — put Homebrew on PATH when it is installed and its bin is
# not on PATH. Returns 1 when there is no Homebrew.
#
# A shell started before Phase 2 installed Homebrew has no /opt/homebrew/bin,
# and make all runs every phase with the PATH it was started with. brew puts
# Homebrew on its own PATH with `brew shellenv`, which reaches brew's process
# alone. Until 2026-09-27 post-install therefore logged topgrade, pyenv and
# pinentry-mac as not installed and skipped them, and build-tools failed with
# "Go is not installed", on the Mac Phase 2 had just installed them on (audit
# 19, W-31).
#
# Only when the bin is missing: shellenv puts Homebrew first on PATH, and a PATH
# that already holds it keeps its order, so a Mac set up from its dotfiles sees
# no change.
homebrew_on_path() {
  local b
  for b in "${BREW_PATHS[@]}"; do
    [[ -x "$b" ]] || continue
    case ":$PATH:" in
      *":${b%/*}:"*) ;;
      *) eval "$("$b" shellenv)" ;;
    esac
    return 0
  done
  return 1
}

# Refresh sudo timestamp to prevent timeout during long-running installs.
# Uses -n (non-interactive) so it never prompts — only extends an active session.
sudo_refresh() { sudo -n -v 2>/dev/null || true; }

# Portable mktemp: GNU mktemp (gnubin on PATH) rejects BSD-style `-t mrk`
# ("too few X's in template"), so always use an explicit template.
mrk_mktemp()   { mktemp    "${TMPDIR:-/tmp}/mrk.XXXXXX"; }
mrk_mktemp_d() { mktemp -d "${TMPDIR:-/tmp}/mrk.XXXXXX"; }

# mrk_lock FILE — take the lock of FILE, before a run reads FILE to change it:
# a directory .NAME.lock beside FILE, made by mkdir, which is atomic, and
# holding this process's id. Each writer reads its file, writes a temp file
# and renames it over the original, so two writers at once lost one change:
# two --skip runs kept one key of two, every time (audit 22, Z-7). A lock
# whose process is gone, after a SIGKILL or a crash, is taken over. Waits up
# to MRK_LOCK_WAIT seconds (30) for another run, then says which and returns
# 1. Release with mrk_unlock_all, from the caller's EXIT trap. Bash 3.2.
MRK_LOCKS=()
mrk_lock() {
  local dir="${1%/*}/.${1##*/}.lock" tries=0 pid
  local limit=$(( ${MRK_LOCK_WAIT:-30} * 10 ))
  until mkdir "$dir" 2>/dev/null; do
    pid=$(cat "$dir/pid" 2>/dev/null) || pid=""
    # An empty pid is a lock still being made, so it is waited for.
    if [[ -n "$pid" ]] && ! kill -0 "$pid" 2>/dev/null; then
      rm -rf "$dir"
      continue
    fi
    if (( tries >= limit )); then
      err "Another mrk run (process ${pid:-unknown}) is changing ${1##*/}, so nothing was changed. If none is running, delete $dir."
      return 1
    fi
    sleep 0.1
    tries=$(( tries + 1 ))
  done
  printf '%s\n' "$$" > "$dir/pid"
  MRK_LOCKS+=("$dir")
}

# mrk_unlock_all — release each lock that mrk_lock took in this process.
mrk_unlock_all() {
  local dir
  for dir in ${MRK_LOCKS[@]+"${MRK_LOCKS[@]}"}; do
    [[ "$(cat "$dir/pid" 2>/dev/null)" == "$$" ]] && rm -rf "$dir"
  done
  MRK_LOCKS=()
}

# mrk_config_entries FILE — print the entries of a list in config/, one a
# line, in the file's order. Every line is an entry except a comment, a line
# that starts with #, and an empty line. The entry is the line as it stands:
# nothing is trimmed and there is no inline comment, because an app name can
# hold a # or end in a space. Returns 1 when FILE cannot be read.
#
# The lists are plain lines so that a program can edit them without a parser:
# mrk Settings, and sync-login-items. post-install runs this on a new
# Mac, so it is bash 3.2.
mrk_config_entries() {
  [[ -r "$1" ]] || return 1
  local line
  while IFS= read -r line || [[ -n "$line" ]]; do
    case "$line" in '#'*) continue ;; esac
    [[ -n "${line//[[:space:]]/}" ]] || continue
    printf '%s\n' "$line"
  done < "$1"
}

# mrk_ignore_entries FILE all|ends — print the names of an ignore list in
# ~/.mrk, one a line, in the file's order. A # starts a comment, on a line of
# its own or after a name, and an empty line is no name. TRIM says what else
# goes: all deletes every space, for sync-ignore, whose names are Homebrew
# tokens; ends trims the start and the end only, for login-items-ignore, whose
# app names can hold a space, as "Chrono Plus" does. A last line with no
# newline is a name too. Returns 1 when FILE cannot be read, and 2 for another
# TRIM. sync and sync-login-items each read their list with it, so the two
# lists differ only in TRIM.
mrk_ignore_entries() {
  [[ -r "$1" ]] || return 1
  case "$2" in all|ends) ;; *) return 2 ;; esac
  local line
  while IFS= read -r line || [[ -n "$line" ]]; do
    line="${line%%#*}"
    if [[ "$2" == all ]]; then
      line="${line//[[:space:]]/}"
    else
      line="${line#"${line%%[![:space:]]*}"}"
      line="${line%"${line##*[![:space:]]}"}"
    fi
    [[ -n "$line" ]] || continue
    printf '%s\n' "$line"
  done < "$1"
}

# mrk_ignore_append FILE NAME HEADER — add NAME at the end of an ignore list.
# When FILE is absent, make it first, with HEADER, a block of comment lines.
# Every line already there stays as it is, in its order. When the last line
# has no newline, add one first, so that NAME does not join that line.
mrk_ignore_append() {
  if [[ ! -f "$1" ]]; then
    mkdir -p "${1%/*}"
    printf '%s\n' "$3" > "$1"
  fi
  if [[ -s "$1" && -n "$(tail -c 1 "$1")" ]]; then
    printf '\n' >> "$1"
  fi
  printf '%s\n' "$2" >> "$1"
}

# app_prefs_why LINE — say why LINE, an entry of config/app-prefs.tsv, is not
# one app, and return 1. Say nothing and return 0 when it is: four fields
# separated by tabs, none empty, which are a defaults domain, the name of a
# plist at the top of mrk-prefs, the full path of an app, and a name to show.
#
# snapshot-prefs writes to a path built from the file field, and post-install
# imports from one, so a field that could leave ~/.mrk/preferences is refused.
# So is an io.github.sevmorris.* domain: snapshot-prefs saves those as a group,
# and must never save KeyVault's. The prefix is written out in snapshot-prefs
# and post-install as well. Bash 3.2, as mrk_config_entries is.
app_prefs_why() {
  local line="$1" domain file app name rest
  local id_re='^[A-Za-z0-9][A-Za-z0-9._-]*$' file_re='^[A-Za-z0-9][A-Za-z0-9._-]*\.plist$'
  if [[ "${line//$'\t'/}" == *[[:cntrl:]]* ]]; then
    echo "it holds a control character"; return 1
  fi
  case "$line" in
    $'\t'* | *$'\t' | *$'\t\t'*) echo "a field is empty"; return 1 ;;
  esac
  IFS=$'\t' read -r domain file app name rest <<< "$line"
  if [[ -z "$name" || -n "$rest" ]]; then
    echo "it does not have four fields, separated by tabs"; return 1
  fi
  if [[ ! "$domain" =~ $id_re ]]; then
    echo "the domain is not a bundle id: $domain"; return 1
  fi
  if [[ "$domain" == io.github.sevmorris.* ]]; then
    echo "snapshot-prefs saves the io.github.sevmorris.* domains as a group: $domain"; return 1
  fi
  if [[ ! "$file" =~ $file_re ]]; then
    echo "the file is not the name of a plist, with no directory: $file"; return 1
  fi
  case "$app" in
    /*.app) ;;
    *) echo "the app is not a full path that ends in .app: $app"; return 1 ;;
  esac
  return 0
}

# mrk_tsv_fields LINE — split LINE, a line of config/defaults.tsv, of
# docs/defaults/descriptions.tsv or of docs/defaults/sections.tsv, into the
# array TSV_FIELDS, each field with its escapes undone (\t a tab, \n a newline,
# \\ a backslash). Return 1, with the reason in TSV_WHY, when LINE holds a
# control character other than a tab or a backslash before anything else.
#
# A variable rather than stdout, because $( ) drops the newlines a field ends
# in. The fields are split here, not with `IFS=$'\t' read`, which takes two
# tabs as one and so loses an empty field. Bash 3.2, as mrk_config_entries is.
mrk_tsv_fields() {
  local rest="$1" f out c n=0
  TSV_FIELDS=() TSV_WHY=""
  if [[ "${rest//$'\t'/}" == *[[:cntrl:]]* ]]; then
    TSV_WHY="it holds a control character other than a tab"; return 1
  fi
  while :; do
    f=${rest%%$'\t'*} out=""
    while [[ -n "$f" ]]; do
      case "$f" in
        \\t*)   out+=$'\t'; f=${f:2} ;;
        \\n*)   out+=$'\n'; f=${f:2} ;;
        \\\\*) out+=\\; f=${f:2} ;;
        \\*)    TSV_WHY="a backslash is not one of \\t, \\n and \\\\"; return 1 ;;
        *)      c=${f%%\\*}; out+=$c; f=${f:${#c}} ;;
      esac
    done
    TSV_FIELDS[n]=$out; n=$((n + 1))
    [[ "$rest" == *$'\t'* ]] || break
    rest=${rest#*$'\t'}
  done
  return 0
}

# mrk_tsv_escape TEXT — show TEXT as one field of such a line: a backslash as
# \\, a tab as \t and a newline as \n, and every other character as it is. So
# mrk_tsv_fields gives TEXT back when TEXT holds no other control character,
# and refuses it when it does: a carriage return, say, which a --check line
# can carry from a value on this Mac (audit 22, Z-6).
mrk_tsv_escape() {
  local s=${1//\\/\\\\}
  s=${s//$'\t'/\\t}
  printf '%s' "${s//$'\n'/\\n}"
}

# mrk_check_line FIELD... — print one line of a --check mode: each FIELD
# escaped by mrk_tsv_escape, a tab between two fields, and a newline at the
# end. The six --check modes print every line with this, so a program reads
# them all by one rule, and loses nothing: split at each tab, then undo the
# escapes in each field. A later version may add a field at the end of a
# line, and a word to a field with a fixed set of words, such as a state. It
# never removes a field, changes their order, or changes what a word means.
#
# No $( ), so no subshell for each field: defaults.sh prints a line for each
# of its keys. Bash 3.2, as mrk_config_entries is.
mrk_check_line() {
  local f sep=""
  for f in "$@"; do
    printf '%s' "$sep"
    mrk_tsv_escape "$f"
    sep=$'\t'
  done
  printf '\n'
}

# defaults_row LINE — split LINE, an entry of config/defaults.tsv, into the
# array DEFAULTS_ROW: domain, key, type, value, when and section, each with its
# escapes undone by mrk_tsv_fields. Return 0 when LINE is one key. When it is
# not, leave the reason in DEFAULTS_WHY and return 1.
#
# Only a string value may hold a tab or a newline: a domain or key with one
# would break the undo file and the --check line.
defaults_row() {
  local id_re='^[A-Za-z0-9][A-Za-z0-9._-]*$' int_re='^-?[0-9]+$'
  local float_re='^-?([0-9]+(\.[0-9]*)?|\.[0-9]+)$'
  DEFAULTS_ROW=() DEFAULTS_WHY=""
  if ! mrk_tsv_fields "$1"; then
    DEFAULTS_WHY=$TSV_WHY; return 1
  fi
  DEFAULTS_ROW=("${TSV_FIELDS[@]}")
  if (( ${#DEFAULTS_ROW[@]} != 6 )); then
    DEFAULTS_WHY="it does not have six fields, separated by tabs"; return 1
  fi
  local domain=${DEFAULTS_ROW[0]} key=${DEFAULTS_ROW[1]} type=${DEFAULTS_ROW[2]}
  local value=${DEFAULTS_ROW[3]} when=${DEFAULTS_ROW[4]} section=${DEFAULTS_ROW[5]}
  if [[ ! "$domain" =~ $id_re ]]; then
    DEFAULTS_WHY="the domain is not NSGlobalDomain or a bundle id: $domain"; return 1
  fi
  if [[ -z "$key" || "$key" == *[[:cntrl:]]* ]]; then
    DEFAULTS_WHY="the key is empty, or holds a tab or a newline"; return 1
  fi
  case "$type" in
    bool)   [[ "$value" == true || "$value" == false ]] || DEFAULTS_WHY="a bool is true or false: $value" ;;
    int)    [[ "$value" =~ $int_re ]] || DEFAULTS_WHY="an int is a whole number: $value" ;;
    float)  [[ "$value" =~ $float_re ]] || DEFAULTS_WHY="a float is a number such as 0.5: $value" ;;
    string) ;;
    *)      DEFAULTS_WHY="the type is not bool, int, float or string: $type" ;;
  esac
  [[ -z "$DEFAULTS_WHY" ]] || return 1
  case "$when" in
    always|trackpad|existing) ;;
    *) DEFAULTS_WHY="when is not always, trackpad or existing: $when"; return 1 ;;
  esac
  if [[ -z "$section" || "$section" == *[[:cntrl:]]* ]]; then
    DEFAULTS_WHY="the section is empty, or holds a tab or a newline"; return 1
  fi
  return 0
}

# defaults_table FILE — read FILE, config/defaults.tsv, into the arrays
# DT_DOMAIN, DT_KEY, DT_TYPE, DT_VALUE, DT_WHEN and DT_SECTION: one element
# for each key, in the order of the file. Say what is wrong with each line that
# is not one key, and with a domain and key on a second line. Return 1 when
# there is any such line, when FILE lists no key, or when it cannot be read.
# defaults.sh reads the table with this, and so does check-defaults-desc, so
# make check refuses a line that defaults.sh would refuse.
defaults_table() {
  local file=$1 entry id seen=$'\n' bad=0
  DT_DOMAIN=() DT_KEY=() DT_TYPE=() DT_VALUE=() DT_WHEN=() DT_SECTION=()
  if [[ ! -r "$file" ]]; then
    err "Cannot read $file"; return 1
  fi
  while IFS= read -r entry; do
    if ! defaults_row "$entry"; then
      err "Not one key, in config/defaults.tsv ($DEFAULTS_WHY): $entry"; bad=1; continue
    fi
    id="${DEFAULTS_ROW[0]}"$'\t'"${DEFAULTS_ROW[1]}"
    case "$seen" in
      *$'\n'"$id"$'\n'*)
        err "config/defaults.tsv has ${DEFAULTS_ROW[0]} ${DEFAULTS_ROW[1]} on two lines"; bad=1; continue ;;
    esac
    seen+="$id"$'\n'
    DT_DOMAIN+=("${DEFAULTS_ROW[0]}");  DT_KEY+=("${DEFAULTS_ROW[1]}")
    DT_TYPE+=("${DEFAULTS_ROW[2]}");    DT_VALUE+=("${DEFAULTS_ROW[3]}")
    DT_WHEN+=("${DEFAULTS_ROW[4]}");    DT_SECTION+=("${DEFAULTS_ROW[5]}")
  done < <(mrk_config_entries "$file")
  if (( bad == 0 && ${#DT_DOMAIN[@]} == 0 )); then
    err "config/defaults.tsv lists no key"; bad=1
  fi
  return "$bad"
}

# defaults_skips FILE — read FILE, config/defaults-skip.tsv, the keys that
# defaults.sh passes over, into SKIP_IDS: the domain and key of each entry,
# with a tab between them and a newline before and after each, for a test
# such as [[ $SKIP_IDS == *$'\n'"$domain"$'\t'"$key"$'\n'* ]]. Read
# config/defaults.tsv with defaults_table first, because each entry must name
# one of its keys. Say what is wrong with each line that is not two fields, a
# domain and a key, escaped as config/defaults.tsv escapes them, and with a
# line that names no key of the table or a key a second time. Then return 1.
# A FILE that does not exist skips nothing. defaults.sh reads the list with
# this, and so does check-defaults-desc, so make check refuses a line that
# defaults.sh would refuse. Bash 3.2, as defaults_table is.
defaults_skips() {
  local file=$1 entry id table=$'\n' bad=0 i
  SKIP_IDS=$'\n'
  [[ -e "$file" ]] || return 0
  if [[ ! -r "$file" ]]; then
    err "Cannot read $file"; return 1
  fi
  for i in "${!DT_DOMAIN[@]}"; do
    table+="${DT_DOMAIN[i]}"$'\t'"${DT_KEY[i]}"$'\n'
  done
  while IFS= read -r entry; do
    if ! mrk_tsv_fields "$entry"; then
      err "Not one key, in config/defaults-skip.tsv ($TSV_WHY): $entry"; bad=1; continue
    fi
    if (( ${#TSV_FIELDS[@]} != 2 )); then
      err "Not one key, in config/defaults-skip.tsv (it does not have two fields, separated by a tab): $entry"
      bad=1; continue
    fi
    id="${TSV_FIELDS[0]}"$'\t'"${TSV_FIELDS[1]}"
    case "$table" in
      *$'\n'"$id"$'\n'*) ;;
      *) err "config/defaults-skip.tsv skips ${TSV_FIELDS[0]} ${TSV_FIELDS[1]}, which is not a key of config/defaults.tsv"
         bad=1; continue ;;
    esac
    case "$SKIP_IDS" in
      *$'\n'"$id"$'\n'*)
        err "config/defaults-skip.tsv has ${TSV_FIELDS[0]} ${TSV_FIELDS[1]} on two lines"; bad=1; continue ;;
    esac
    SKIP_IDS+="$id"$'\n'
  done < <(mrk_config_entries "$file")
  return "$bad"
}

# defaults_desc_row LINE — split LINE, an entry of
# docs/defaults/descriptions.tsv, into the array DESC_ROW: domain, key, title,
# category, default, preference, description, why and background, each with
# its escapes undone by mrk_tsv_fields. Return 0 when LINE is one description.
# When it is not, leave the reason in DESC_WHY and return 1.
#
# The prose fields may hold a newline. The domain and key are those of
# config/defaults.tsv, and the title and category are one line each.
defaults_desc_row() {
  local id_re='^[A-Za-z0-9][A-Za-z0-9._-]*$' i
  local field_names=(domain key title category default preference description why background)
  DESC_ROW=() DESC_WHY=""
  if ! mrk_tsv_fields "$1"; then
    DESC_WHY=$TSV_WHY; return 1
  fi
  DESC_ROW=("${TSV_FIELDS[@]}")
  if (( ${#DESC_ROW[@]} != 9 )); then
    DESC_WHY="it does not have nine fields, separated by tabs"; return 1
  fi
  if [[ ! "${DESC_ROW[0]}" =~ $id_re ]]; then
    DESC_WHY="the domain is not NSGlobalDomain or a bundle id: ${DESC_ROW[0]}"; return 1
  fi
  for i in 1 2 3; do
    if [[ -z "${DESC_ROW[i]//[[:space:]]/}" || "${DESC_ROW[i]}" == *[[:cntrl:]]* ]]; then
      DESC_WHY="the ${field_names[i]} is empty, or holds a tab or a newline"; return 1
    fi
  done
  if [[ -z "${DESC_ROW[6]//[[:space:]]/}" ]]; then
    DESC_WHY="the description is empty"; return 1
  fi
  case "${DESC_ROW[5]}" in
    true|false) ;;
    *) DESC_WHY="preference is not true or false: ${DESC_ROW[5]}"; return 1 ;;
  esac
  return 0
}

# defaults_desc_table FILE — read FILE, docs/defaults/descriptions.tsv, into
# the arrays DD_DOMAIN and DD_KEY: one element for each description, in the
# order of the file. Say what is wrong with each line that is not one
# description, and with a domain and key on a second line. Return 1 when there
# is any such line, or when FILE cannot be read. check-defaults-desc reads the
# file with this.
defaults_desc_table() {
  local file=$1 entry id seen=$'\n' bad=0
  DD_DOMAIN=() DD_KEY=()
  if [[ ! -r "$file" ]]; then
    err "Cannot read $file"; return 1
  fi
  while IFS= read -r entry; do
    if ! defaults_desc_row "$entry"; then
      err "Not one description, in docs/defaults/descriptions.tsv ($DESC_WHY): $entry"; bad=1; continue
    fi
    id="${DESC_ROW[0]}"$'\t'"${DESC_ROW[1]}"
    case "$seen" in
      *$'\n'"$id"$'\n'*)
        err "docs/defaults/descriptions.tsv has ${DESC_ROW[0]} ${DESC_ROW[1]} on two lines"; bad=1; continue ;;
    esac
    seen+="$id"$'\n'
    DD_DOMAIN+=("${DESC_ROW[0]}");  DD_KEY+=("${DESC_ROW[1]}")
  done < <(mrk_config_entries "$file")
  return "$bad"
}

# defaults_sections_table FILE — read FILE, docs/defaults/sections.tsv, into
# the array DS_SECTION: one element for each section it describes, in the
# order of the file. Say what is wrong with each line that is not one section
# (two fields, the section and its description, each with its escapes undone
# by mrk_tsv_fields, neither empty, the section on one line), and with a
# section on a second line. Return 1 when there is any such line, or when FILE
# cannot be read. check-defaults-desc reads the file with this.
defaults_sections_table() {
  local file=$1 entry why seen=$'\n' bad=0
  DS_SECTION=()
  if [[ ! -r "$file" ]]; then
    err "Cannot read $file"; return 1
  fi
  while IFS= read -r entry; do
    why=""
    if ! mrk_tsv_fields "$entry"; then
      why=$TSV_WHY
    elif (( ${#TSV_FIELDS[@]} != 2 )); then
      why="it does not have two fields, separated by tabs"
    elif [[ -z "${TSV_FIELDS[0]//[[:space:]]/}" || "${TSV_FIELDS[0]}" == *[[:cntrl:]]* ]]; then
      why="the section is empty, or holds a tab or a newline"
    elif [[ -z "${TSV_FIELDS[1]//[[:space:]]/}" ]]; then
      why="the description is empty"
    fi
    if [[ -n "$why" ]]; then
      err "Not one section, in docs/defaults/sections.tsv ($why): $entry"; bad=1; continue
    fi
    case "$seen" in
      *$'\n'"${TSV_FIELDS[0]}"$'\n'*)
        err "docs/defaults/sections.tsv has ${TSV_FIELDS[0]} on two lines"; bad=1; continue ;;
    esac
    seen+="${TSV_FIELDS[0]}"$'\n'
    DS_SECTION+=("${TSV_FIELDS[0]}")
  done < <(mrk_config_entries "$file")
  return "$bad"
}

# The lines of an undo file that delete a whole preferences domain: those
# post-install appends to defaults-rollback.sh for each plist it imports,
# `defaults delete DOMAIN >/dev/null 2>&1 || true`. Every other line there puts
# back or removes one key. Run long after the import, a whole-domain delete
# takes with it every setting made in that app since, so uninstall and nuke-mrk
# offer these lines apart from the rest. Until 2026-09-27 "Run macOS defaults
# rollback now?" ran them all: on this Mac, 33 apps' preferences, iTerm2's,
# Raycast's, Keka's and the owner's own apps' among them (audit 19, W-13).
# nuke-mrk sources nothing, so it keeps its own copy of the pattern;
# tests/undo-files.sh checks that the two agree.
MRK_WHOLE_DOMAIN_UNDO='^defaults delete [^ ]+ >/dev/null 2>&1 \|\| true$'

# rollback_domains FILE — the domains FILE deletes whole, one to a line
rollback_domains() {
  { grep -E "$MRK_WHOLE_DOMAIN_UNDO" "$1" 2>/dev/null || true; } | awk '{print $3}'
}

# run_rollback FILE settings|domains — run FILE's per-key lines, or only its
# whole-domain deletes, from a copy
run_rollback() {
  local tmp rc=0
  tmp=$(mrk_mktemp) || return 1
  if [[ "$2" == domains ]]; then
    { printf '#!/usr/bin/env bash\n'; grep -E "$MRK_WHOLE_DOMAIN_UNDO" "$1" || true; } > "$tmp"
  else
    { grep -vE "$MRK_WHOLE_DOMAIN_UNDO" "$1" || true; } > "$tmp"
  fi
  bash "$tmp" || rc=$?
  rm -f "$tmp"
  return "$rc"
}

# mrk_serves_home ROOT — ROOT is the checkout ~ is linked to: $MRK_ROOT when it
# is set, ~/mrk otherwise. Compared as resolved paths, so a checkout under a
# symlink still counts. The Makefile's MRK_HOME, update-full and mrk-status read
# MRK_ROOT the same way.
#
# setup and post-install link ~/bin, the dotfiles and four more paths into the
# checkout that runs them. Until 2026-09-27 they did that from any checkout, so
# a run from a worktree repointed ~ at the worktree, and removing the worktree
# left every link dangling: a new shell started without .zshrc (audit 19, W-5).
# Module 15's T-2 was the same fault in build-tools.
mrk_serves_home() {
  local want have
  want="$(cd "${MRK_ROOT:-$HOME/mrk}" 2>/dev/null && pwd -P)" || return 1
  have="$(cd "$1" 2>/dev/null && pwd -P)" || return 1
  [[ "$want" == "$have" ]]
}

# mrk_is_dotfile PATH — PATH, an entry at the top of dotfiles/, is one setup
# links into ~: a regular file, not a directory or a symlink, and not
# documentation, an example or Finder's .DS_Store. scripts/status and
# mrk-status (checkDotfiles) apply the same rule.
#
# Until 2026-09-27 setup linked whatever was on disk there. Claude Code creates
# dotfiles/.claude/ for a session started in that folder, and .gitignore has
# listed it since the first commit: setup then moved the real ~/.claude, with
# its settings, sessions and memory, into ~/.mrk/backups and linked ~/.claude
# into the repository. ~/.DS_Store became a link too (audit 19, W-4).
mrk_is_dotfile() {
  [[ -f "$1" && ! -L "$1" ]] || return 1
  case "${1##*/}" in
    *.example|README*|*.md|.DS_Store) return 1 ;;
  esac
}

# git_clone_pinned URL TAG COMMIT DEST — clone URL at TAG into DEST, but only
# when TAG still names COMMIT.
#
# A tag can be moved and a commit id cannot, so the commit is the pin and the
# tag is only how to fetch it. The clone goes into a temporary directory beside
# DEST and is moved into place only after the check, so a refused clone leaves
# nothing where a shell would source it. Used for code every shell loads: nvm
# and the zsh plugins. Until 2026-09-18 nvm arrived by piping its install script
# from a tag into bash, with nothing checked. The reason for a refusal goes to
# stderr; the caller decides what a refusal costs.
git_clone_pinned() {
  local url="$1" tag="$2" commit="$3" dest="$4" parent tmp head
  if [[ -e "$dest" || -L "$dest" ]]; then
    warn "$dest already exists — not cloning over it"
    return 1
  fi
  parent="$(dirname "$dest")"
  mkdir -p "$parent" || return 1
  tmp="$(mktemp -d "$parent/.$(basename "$dest").XXXXXX")" || return 1
  if ! git -c advice.detachedHead=false clone -q --depth=1 --branch "$tag" "$url" "$tmp" 2>/dev/null; then
    rm -rf "$tmp"
    warn "could not clone $url at $tag"
    return 1
  fi
  head="$(git -C "$tmp" rev-parse HEAD 2>/dev/null || true)"
  if [[ "$head" != "$commit" ]]; then
    rm -rf "$tmp"
    warn "$url: $tag is now ${head:-unreadable}, not the pinned $commit — refused"
    info "A moved tag is a reason to look before installing, not to clone it by hand."
    return 1
  fi
  mv "$tmp" "$dest" || { rm -rf "$tmp"; return 1; }
}

# macOS-only guard
check_macos() {
  if [[ "$(uname -s)" != "Darwin" ]]; then
    echo "Error: This script is designed for macOS only." >&2
    echo "Detected OS: $(uname -s)" >&2
    exit 1
  fi
}

# Log rotation
setup_logging() {
  mkdir -p "$STATE_DIR"
  if [[ -f "$LOGFILE" ]] && [[ $(wc -c < "$LOGFILE" 2>/dev/null || echo 0) -gt $LOG_MAX_SIZE ]]; then
    mv "$LOGFILE" "${LOGFILE}.$(date +%s).old" 2>/dev/null || true
    echo "[mrk] Rotated log file (exceeded $((LOG_MAX_SIZE / 1024 / 1024))MB)" >&2
  fi
}

# Ensure DRY_RUN is defined (default 0 if not set by caller)
: "${DRY_RUN:=0}"

# Report plist entries where a suggestive key NAME is paired with a substantial
# <string> value. The name alone is not evidence: Keka stores ExportPassword as
# <false/> and iTerm2 stores AiMaxTokens as <integer>. Flagging those would
# train the user to wave the gate through.
# Input must be xml1. Prints "<lineno>:<key line>" for each hit.
_scan_plist_key_values() {
  awk '
    /<[kK][eE][yY]>/ {
      if (tolower($0) ~ /<key>[^<]*(api[_-]?key|token|secret|password|passphrase|credential)s?<\/key>/) {
        keyline = $0; keyno = NR; pending = 1
      } else { pending = 0 }
      next
    }
    pending {
      if (match($0, /<string>[^<]*<\/string>/)) {
        # inner text = match minus "<string>" (8) and "</string>" (9)
        if (RLENGTH - 17 >= 12) printf "%d:%s\n", keyno, keyline
      }
      pending = 0
    }
  ' "$1" 2>/dev/null || true
}

# Scan files for patterns that look like secrets (API keys, tokens, private keys).
# Prints findings to stderr; returns 1 if any match, 0 if clean.
#
# Three complementary classes:
#   1. credential material that identifies itself (private keys)
#   2. field NAMES that conventionally hold a credential — catches a secret
#      whose value has no recognisable shape (a bare hex string, say)
#   3. value SHAPES with a vendor prefix — catches a secret filed under a
#      field name we do not recognise
#
# Patterns must compile under BSD grep, which is what /usr/bin/grep resolves to
# on macOS. It rejects an empty alternative such as `(RSA |EC |)` outright, and
# every pattern is passed with `-e` because several begin with `-`. A pattern
# that fails to compile is treated as a scan failure below, never as "clean".
scan_for_secrets() {
  (( $# == 0 )) && return 0

  # Case-INSENSITIVE: field names, and material that identifies itself.
  local -a patterns_i=(
    '-----BEGIN ([A-Z0-9]+ )?PRIVATE KEY-----'
    '(api[_-]?key|apikey|secret[_-]?key|access[_-]?token|auth[_-]?token|client[_-]?secret|password|passphrase|token)['\''"]?[[:space:]]*[:=][[:space:]]*['\''"]?[A-Za-z0-9_./+-]{12,}'
    'Bearer[[:space:]]+[A-Za-z0-9._-]{20,}'
  )

  # Case-SENSITIVE: vendor prefixes are defined by their exact casing, and
  # matching them with -i turns them into base64 noise — `AIza…` folded to
  # case-insensitive matched a <data> blob in a real BetterSnapTool.plist.
  # Case-sensitive, these produce zero hits across all 14 exported plists here.
  local -a patterns_s=(
    'sk-(ant-)?[A-Za-z0-9_-]{20,}'          # OpenAI sk- / sk-proj-, Anthropic sk-ant-
    'gh[pousr]_[A-Za-z0-9]{30,}'            # GitHub classic PAT / OAuth / refresh
    'github_pat_[A-Za-z0-9_]{20,}'          # GitHub fine-grained PAT
    'AKIA[0-9A-Z]{16}'                      # AWS access key id
    'xox[baprs]-[A-Za-z0-9-]{10,}'          # Slack
    'AIza[0-9A-Za-z_-]{35}'                 # Google API key
  )
  local pat file hits=0 line target tmp_xml out rc pass gflags
  local -a active
  for file in "$@"; do
    # A symlink commits its target PATH, not the target's content, so there is
    # nothing of it to scan; following it read a file that was not being
    # committed. A directory here is a submodule pointer.
    [[ -L "$file" || -d "$file" ]] && continue

    # Anything else that cannot be read is a bug in the caller's file list,
    # and it used to be skipped as though it were clean. That is how a secret
    # got past every commit gate in a sandbox on 2026-09-10: git C-quotes an
    # unusual name ("caf\303\251.txt"), and mrk-push run from a subdirectory
    # handed over root-relative paths. Each named no file, so nothing was
    # read and the scan returned clean. Fail closed, as for a bad pattern.
    if [[ ! -f "$file" || ! -r "$file" ]]; then
      err "secret scan could not read ${file} — treating it as a failure"
      hits=1
      continue
    fi

    # Binary plists are not greppable — the patterns below would silently match
    # nothing. snapshot-prefs converts its own `defaults export` output, but
    # Application Support and config-tree files are copied verbatim and are
    # routinely bplist00 (Loopback Devices.plist, SoundSource Sources.plist).
    # Scan an xml1 copy; the stored file is left untouched.
    target="$file"
    tmp_xml=""
    if [[ "$(head -c 8 "$file" 2>/dev/null)" == "bplist00" ]]; then
      tmp_xml="$(mrk_mktemp)"
      if plutil -convert xml1 -o "$tmp_xml" "$file" 2>/dev/null; then
        target="$tmp_xml"
      else
        warn "could not convert $file to xml1 — scanning raw bytes"
        rm -f "$tmp_xml"
        tmp_xml=""
      fi
    fi

    for pass in i s; do
      if [[ "$pass" == i ]]; then active=("${patterns_i[@]}"); gflags=-Ein
      else                        active=("${patterns_s[@]}"); gflags=-En
      fi
      for pat in "${active[@]}"; do
        # -e because several patterns begin with `-`. rc 0 = match, 1 = no
        # match, >1 = grep could not run the pattern at all.
        rc=0
        out=$(grep "$gflags" -e "$pat" "$target" 2>/dev/null) || rc=$?
        if (( rc > 1 )); then
          # A pattern that does not compile previously reported "clean". For a
          # gate that blocks a push, failing closed is the only safe reading.
          err "secret scan FAILED on ${file} (grep rc=${rc}) — pattern: ${pat:0:60}"
          hits=1
          continue
        fi
        while IFS= read -r line; do
          [[ -z "$line" ]] && continue
          err "possible secret in ${file}: ${line:0:120}"
          hits=1
        done <<< "$out"
      done
    done

    # Suggestive plist key name AND a substantial <string> value. The name
    # alone is not enough: Keka stores ExportPassword as <false/> and iTerm2
    # stores AiMaxTokens as <integer>, and flagging those trains the user to
    # dismiss the gate.
    while IFS= read -r line; do
      [[ -z "$line" ]] && continue
      err "possible secret in ${file}: ${line:0:120}"
      hits=1
    done < <(_scan_plist_key_values "$target")

    [[ -n "$tmp_xml" ]] && rm -f "$tmp_xml"
  done
  return "$hits"
}

# Warn or abort when staged/content files look like secrets.
# With NONINTERACTIVE=1, abort instead of prompting.
require_clean_secrets() {
  scan_for_secrets "$@" && return 0
  warn "Potential secrets detected in files above."
  if (( ${NONINTERACTIVE:-0} )); then
    err "Aborting (NONINTERACTIVE=1)."
    return 1
  fi
  if [[ ! -t 0 ]]; then
    err "Aborting (not a TTY — cannot confirm)."
    return 1
  fi
  printf '%s  Push/commit anyway?%s ' "$_YLW" "$_R" >&2
  local _ans
  read -r _ans </dev/tty
  _ans=$(printf '%s' "$_ans" | tr '[:upper:]' '[:lower:]')
  [[ "$_ans" =~ ^(y|yes)$ ]]
}

# commit_paths ARRAY REPO TARGET — fill ARRAY with the absolute path of every
# file whose content the next commit would carry: the list to hand to
# require_clean_secrets. TARGET is --cached for what is staged now, or HEAD
# for what `git add -u` is about to stage, which is the dry-run view.
#
# It replaces `git diff --cached --name-only --diff-filter=AM`, the list all
# three commit gates used, which let a secret reach a remote in a sandbox on
# 2026-09-10 in three separate ways:
#   - git C-quotes an unusual name, and "caf\303\251.txt" is not a path;
#   - a staged rename is R, not A, so the renamed file was never read;
#   - a symlink replaced by a regular file is T, not M.
# -z stops the quoting, and =d keeps every status except deletion, so a rename
# and a type change are both listed, by their new path. The paths are made
# absolute because --name-only answers relative to the top level, not to the
# current directory — and a relative name the scanner resolves from the
# current directory reads whatever file of that name happens to be there.
#
# Returns 1 with ARRAY empty when git cannot produce the list. A caller must
# not commit then: an empty list scans clean.
commit_paths() {
  # eval on a validated name rather than `declare -n`: namerefs need bash 4.3,
  # and this library is sourced by scripts with no bash-4 guard (see confirm).
  # The paths themselves never pass through eval — only `$_cp_top/$_cp_f`,
  # quoted, which eval expands as variables. Prefixed locals keep a caller's
  # array name from colliding with this function's own.
  local _cp_name=$1 _cp_repo=$2 _cp_target=$3 _cp_top _cp_tmp _cp_f
  [[ "$_cp_name" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || return 1
  eval "$_cp_name=()"
  _cp_top=$(git -C "$_cp_repo" rev-parse --show-toplevel 2>/dev/null) || return 1
  _cp_tmp=$(mrk_mktemp) || return 1
  if ! git -C "$_cp_repo" diff "$_cp_target" --name-only --diff-filter=d -z -- >"$_cp_tmp"; then
    rm -f "$_cp_tmp"
    return 1
  fi
  while IFS= read -r -d '' _cp_f; do
    eval "$_cp_name+=(\"\$_cp_top/\$_cp_f\")"
  done <"$_cp_tmp"
  rm -f "$_cp_tmp"
}

# project_repos ROOT REPOS OTHERS — fill the array named REPOS with the path,
# relative to ROOT, of every git repository a sweep of ROOT should cover, and
# OTHERS with every folder that holds none. pushall pushes exactly the REPOS
# list and snapshot-prefs records exactly the same list in the manifest, so
# the two cannot disagree about what counts as a project.
#
#   ROOT/repo/            a repository                    → REPOS "repo"
#   ROOT/folder/repo/     one level down, in a folder
#                         that is not one itself          → REPOS "folder/repo"
#   ROOT/folder/other/    beside such a repo, not one     → OTHERS "folder/other"
#   ROOT/folder/          no repository at either level   → OTHERS "folder"
#   ROOT/name.git/        a bare repository               → neither
#
# One level down because that is how a folder wraps a project here —
# FloppyLetters/FloppyLetter2601, and JustIn/JustIn until JustIn was retired —
# and until 2026-09-10 neither pushall nor the manifest looked, so both repos
# were invisible to them. Never deeper, and never inside a repository, so a worktree kept in a
# repo is not mistaken for a project. A .git *file* (a linked worktree, whose
# repository lives elsewhere) is neither listed nor reported. Nor is a bare
# repository named *.git, such as DoublEnder's Cloud overlay: it has no working
# tree of its own to sweep, and pushall and snapshot-prefs look for it apart.
#
# eval on validated names, as commit_paths does: this library stays
# bash-3.2-clean, and the paths are expanded as variables, never as code.
project_repos() {
  local _pr_root=$1 _pr_repos=$2 _pr_other=$3 _pr_top _pr_sub _pr_t _pr_s _pr_nested
  [[ "$_pr_repos" =~ ^[A-Za-z_][A-Za-z0-9_]*$ && "$_pr_other" =~ ^[A-Za-z_][A-Za-z0-9_]*$ ]] || return 1
  eval "$_pr_repos=()"
  eval "$_pr_other=()"
  for _pr_top in "$_pr_root"/*/; do
    _pr_top=${_pr_top%/}
    [[ -d "$_pr_top" ]] || continue        # the unexpanded glob of an empty ROOT
    _pr_t=${_pr_top##*/}
    [[ "$_pr_t" == *.git && -f "$_pr_top/HEAD" && -d "$_pr_top/objects" ]] && continue
    if [[ -d "$_pr_top/.git" ]]; then
      eval "$_pr_repos+=(\"\$_pr_t\")"
      continue
    fi
    [[ -e "$_pr_top/.git" ]] && continue
    _pr_nested=0
    for _pr_sub in "$_pr_top"/*/; do
      _pr_sub=${_pr_sub%/}
      [[ -d "$_pr_sub/.git" ]] || continue
      _pr_s="$_pr_t/${_pr_sub##*/}"
      eval "$_pr_repos+=(\"\$_pr_s\")"
      _pr_nested=1
    done
    if (( _pr_nested )); then
      for _pr_sub in "$_pr_top"/*/; do
        _pr_sub=${_pr_sub%/}
        [[ -e "$_pr_sub/.git" ]] && continue
        _pr_s="$_pr_t/${_pr_sub##*/}"
        eval "$_pr_other+=(\"\$_pr_s\")"
      done
    else
      eval "$_pr_other+=(\"\$_pr_t\")"
    fi
  done
  return 0
}

# git_in_progress REPO — print what REPO is in the middle of and return 0, or
# return 1 when it is idle.
#
# Anything that stages with `git add -u` or `-A` and then commits must leave
# such a repository alone. add -u marks every conflicted file resolved,
# conflict markers and all, and the commit then concludes the merge; pushall
# did exactly that to a sandbox repo on 2026-09-10 and pushed `<<<<<<< HEAD`
# to its remote. The last test catches a conflicted `git stash pop`, which
# leaves unmerged files and no *_HEAD behind.
git_in_progress() {
  local repo=$1 gd
  gd=$(git -C "$repo" rev-parse --absolute-git-dir 2>/dev/null) || return 1
  if   [[ -e "$gd/MERGE_HEAD" ]];                   then echo "merge in progress"
  elif [[ -e "$gd/CHERRY_PICK_HEAD" ]];             then echo "cherry-pick in progress"
  elif [[ -e "$gd/REVERT_HEAD" ]];                  then echo "revert in progress"
  elif [[ -d "$gd/rebase-merge" ]];                 then echo "rebase in progress"
  elif [[ -e "$gd/rebase-apply/applying" ]];        then echo "git am in progress"
  elif [[ -d "$gd/rebase-apply" ]];                 then echo "rebase in progress"
  elif [[ -e "$gd/BISECT_LOG" ]];                   then echo "bisect in progress"
  elif [[ -n "$(git -C "$repo" ls-files -u 2>/dev/null)" ]]; then echo "unresolved conflicts"
  else return 1
  fi
}

# topgrade_verdict RC LOG — say what topgrade's exit status RC means, from the
# Summary it printed into LOG, a recording of the run.
#
# topgrade exits 1 when any step failed, and with no_retry and assume_yes, as
# assets/topgrade.toml sets them, it runs every step first and stops for none.
# So a run that upgraded everything but one cask ends, after its last clean-up
# command, on a bare failure status, and make reports "*** [update] Error 1",
# which reads as though the run broke off. On 2026-09-30 that was MacWhisper's
# download returning 404: sixteen casks, eight formulae and every other step
# had completed. topgrade prints its Summary only once every step has run, so
# the Summary is the evidence: with it, this names the steps that failed and
# says the rest ran; without it, it says the run stopped short, and never that
# everything ran.
#
# topgrade draws a step's header two ways: "── 20:04:24 - Summary ────" at a
# terminal, in U+2500, and "―― 20:04:24 - Summary ――" away from one, in
# U+2015. Until 2026-10-01 only the first was read, so a run with no terminal
# was told that topgrade had stopped before its summary when it had not. A
# command after the Summary that fails is not in it: topgrade runs the ones
# after it and exits 1, which is the "though its summary shows" case below.
#
# Every line goes to stderr through printf, in this file's own marks, and not
# through warn, info and ok. update-full sources bin/lib/common.sh after this
# file, and that file's info is a "→" line on stdout: until 2026-10-01 the
# verdict's first line went to stderr there and its next two to stdout, so
# `update-full 2>/dev/null` showed the two without the one they belong to
# (audit 20, X-8).
topgrade_verdict() {
  local rc=$1 log=$2 found n=0 failed=0 after=0 names="" cleanup=""
  local _w="${_YLW}  ⚠${_R}" _g="${_GRN}  ✓${_R}" _i="   "
  # Colour codes, and the window title topgrade sets before each header, which
  # shares the header's line when the terminal reports no width.
  #
  # In the C locale, set for this pipeline alone: the recording is read as
  # bytes. It holds the output of every package manager topgrade ran, and in a
  # UTF-8 locale macOS's sed stops at the first byte that is not UTF-8, one
  # file name in Latin-1 say, with "illegal byte sequence". awk then never saw
  # the Summary below that line, and until 2026-10-01 a run in which every step
  # had run was told that topgrade had stopped before its summary (audit 20,
  # X-2). The header patterns are byte strings and match the same.
  found=$(export LC_ALL=C; sed -e $'s/\x1b\\[[0-9;?]*[A-Za-z]//g' -e $'s/\x1b][^\x07]*\x07//g' "$log" 2>/dev/null | tr -d '\r' | awk '
    /^(──|――) (.* - )?Summary (─|―)/ { insum = 1; seen = 1; n = 0; f = 0; post = 0; names = ""; next }
    insum && /^(──|――) /    { insum = 0 }
    insum && /: OK$/        { n++; next }
    insum && /: FAILED$/    { n++; f++; sub(/: FAILED$/, ""); names = names (names == "" ? "" : ", ") $0; next }
    seen && !insum && /^(──|――) / { post++ }
    END { if (seen) printf "%d\t%d\t%d\t%s\n", n, f, post, names }')
  if [[ -z "$found" ]]; then
    if (( rc != 0 )); then
      printf '%s %s\n' "$_w" "topgrade stopped before its summary (exit $rc): not every step ran. Its last output is above." >&2
    fi
    return 0
  fi
  IFS=$'\t' read -r n failed after names <<< "$found"
  if (( failed > 0 )); then
    printf '%s %s\n' "$_w" "Update finished: every step ran. $failed of $n failed: $names." >&2
    if (( after == 1 )); then
      cleanup=", and the clean-up command after them ran"
    elif (( after > 1 )); then
      cleanup=", and the $after clean-up commands after them ran"
    fi
    printf '%s %s\n' "$_i" "Nothing was interrupted: the other $(( n - failed )) succeeded$cleanup." >&2
    # make sets MAKELEVEL for a recipe: only there does an "Error" line follow.
    if [[ -n "${MAKELEVEL:-}" ]]; then
      printf '%s %s\n' "$_i" "The exit status is $rc for the failed step alone, which make reports next as \"Error $rc\"." >&2
    else
      printf '%s %s\n' "$_i" "The exit status is $rc for the failed step alone." >&2
    fi
  elif (( rc != 0 )); then
    printf '%s %s\n' "$_w" "topgrade exited $rc, though its summary shows no failed step: a command after the summary failed. See above." >&2
  elif (( n == 1 )); then
    printf '%s %s\n' "$_g" "Update finished: its one step succeeded." >&2
  else
    printf '%s %s\n' "$_g" "Update finished: all $n steps succeeded." >&2
  fi
}

# MRK_NOT_AT_LOGIN — the apps that must not open at login. Each one adds itself
# to the login items without asking:
# - NordVPN: its installer opens the app after every install and upgrade, and
#   the app then registers itself to open at login, whatever its own "start on
#   boot" setting says. It takes itself off again at its next launch, which is
#   the next login: one unwanted start per cask upgrade.
# - Google Drive: it adds itself at every launch while its own AutoStartOnLogin
#   setting is on, which is the default. post-install turns that setting off.
# Seen in the unified log on 2026-10-18: SMAppService's register for NordVPN,
# addSFLItemWithURL for Google Drive.
# shellcheck disable=SC2034  # read by the scripts that source this file
MRK_NOT_AT_LOGIN=("Google Drive" "NordVPN")

# remove_unwanted_login_items — delete each login item that MRK_NOT_AT_LOGIN
# names, and say which it deleted. It is silent when there is none. Returns 1,
# with a warning, when System Events cannot be asked. run_topgrade and
# post-install run it; it writes through printf, as topgrade_verdict does, so
# that bin/lib/common.sh's warn and ok cannot move it to stdout.
#
# The script is in -e lines, not a here-document: bash 3.2, which runs
# post-install on a new Mac, reads a quote inside a here-document in $(...) as
# shell quoting, and then cannot parse the rest of this file.
remove_unwanted_login_items() {
  local out name
  [[ "$(uname -s)" == Darwin ]] || return 0
  if ! out=$(osascript \
      -e 'on run argv' \
      -e '  set removed to {}' \
      -e '  tell application "System Events"' \
      -e '    repeat with i from 1 to count of argv' \
      -e '      set appName to item i of argv' \
      -e '      if (count of (every login item whose name is appName)) > 0 then' \
      -e '        delete (every login item whose name is appName)' \
      -e '        set end of removed to appName' \
      -e '      end if' \
      -e '    end repeat' \
      -e '  end tell' \
      -e "  set AppleScript's text item delimiters to linefeed" \
      -e '  return removed as text' \
      -e 'end run' \
      "${MRK_NOT_AT_LOGIN[@]}" 2>/dev/null); then
    printf '%s %s\n' "${_YLW}  ⚠${_R}" "Could not read the login items, so these apps can open at login: ${MRK_NOT_AT_LOGIN[*]}." >&2
    printf '    %s\n' "Give Automation access to System Events in System Settings → Privacy & Security → Automation." >&2
    return 1
  fi
  while IFS= read -r name; do
    [[ -n "$name" ]] || continue
    printf '%s %s\n' "${_GRN}  ✓${_R}" "Removed $name from the login items. It had added itself again." >&2
  done <<< "$out"
}

# run_topgrade [ARGS...] — run topgrade, delete the login items that
# MRK_NOT_AT_LOGIN names, then say what topgrade's exit status means
# (topgrade_verdict). Returns topgrade's status. make update, the update shell
# function and update-full all run it. A cask upgrade is what puts NordVPN back
# in the login items. A dry run (-n, --dry-run) changes nothing, so it deletes
# nothing.
#
# At a terminal the run is recorded through script(1), which gives topgrade a
# terminal of its own, so its colours, progress bars and sudo prompt are as
# they were; script returns the command's status. Without a terminal it is a
# plain tee. The recording is removed afterwards.
#
# It is removed on INT, TERM and HUP too. Until 2026-10-01 only the last line
# removed it, and a run interrupted away from a terminal, `make update | tee
# log` and Ctrl-C say, left the run's output so far in $TMPDIR (audit 20, X-4).
# The trap removes the file, puts the caller's traps back, and sends the signal
# again, so the shell still ends as the signal ends it, or as the caller's own
# trap decides. At a terminal Ctrl-C reaches topgrade through script, and the
# run ends by the last lines here.
run_topgrade() {
  local log rc=0 saved sig arg dry=0
  for arg in "$@"; do
    case "$arg" in -n|--dry-run) dry=1 ;; esac
  done
  if ! log=$(mrk_mktemp); then
    topgrade "$@" || rc=$?
    (( dry )) || remove_unwanted_login_items || true
    return "$rc"
  fi
  saved=$(trap -p INT TERM HUP)
  for sig in INT TERM HUP; do
    # shellcheck disable=SC2064  # the path, the traps and the signal as they are now
    trap "rm -f $(printf '%q' "$log")
trap - INT TERM HUP
$saved
kill -s $sig \$\$" "$sig"
  done
  if [[ -t 0 && -t 1 && "$(uname -s)" == Darwin ]] && command -v script >/dev/null 2>&1; then
    script -q "$log" topgrade "$@" || rc=$?
  else
    topgrade "$@" 2>&1 | tee "$log"
    rc=${PIPESTATUS[0]}
  fi
  (( dry )) || remove_unwanted_login_items || true
  topgrade_verdict "$rc" "$log"
  rm -f "$log"
  trap - INT TERM HUP
  eval "$saved"
  return "$rc"
}

# run_update [--formulae | --casks] — make update. With no argument it upgrades
# everything: run_topgrade, or brew update and brew upgrade where topgrade is
# not installed. --formulae runs brew update and upgrades the formulae alone.
# --casks upgrades the casks alone, with --greedy for the casks that update
# themselves, and then deletes the login items MRK_NOT_AT_LOGIN names, as
# run_topgrade does, because a cask upgrade puts NordVPN back. These are the
# commands of topgrade's brew_formula and brew_cask steps. Neither option runs
# topgrade, which asks for sudo first and runs its post_commands with any
# --only. Returns brew's status, or 2 for any other argument, on a ✗ line.
#
# mrk-status gives each its own line in Upkeep, so the formulae can be
# upgraded while the apps that a cask upgrade replaces are open. Until
# 2026-11-05 make update took no ARGS, and one line and one fix covered both.
run_update() {
  local rc=0
  if (( $# == 0 )); then
    if command -v topgrade >/dev/null 2>&1; then
      run_topgrade "$@" || rc=$?
    else
      { brew update && brew upgrade; } || rc=$?
    fi
    return "$rc"
  fi
  if (( $# > 1 )); then
    err "make update takes one ARGS, --formulae or --casks, or none: $*"
    return 2
  fi
  case "$1" in
    --formulae)
      { brew update && brew upgrade --formula; } || rc=$?
      ;;
    --casks)
      brew upgrade --cask --greedy || rc=$?
      remove_unwanted_login_items || true
      ;;
    *)
      err "unknown argument: $1. make update takes ARGS=--formulae or ARGS=--casks, or none."
      return 2
      ;;
  esac
  return "$rc"
}

# tool_freshness REPO BINDIR — for each Go tool mrk builds, print its name and
# its state, tab-separated: "ok"; "stale", when a source under tools/<dir> or
# tools/theme — go.mod and go.sum included, since a dependency bump changes the
# binary without touching a .go file, and a .tsv file, since mrk-picker embeds
# its description table — is newer than BINDIR/NAME; or "missing". All three
# tools import the shared theme module, so a change there makes each one stale.
#
# maintain and mrk-status both read it. Until 2026-09-30 this was maintain's
# own loop, using `find -newer` on the ~/bin link, which compares with the
# target only on BSD find; -nt follows the link with either.
tool_freshness() {
  local repo=$1 bindir=$2 name dir bin f state
  for name in mrk-picker mrk-status mrk-menu; do
    case "$name" in
      mrk-picker) dir=picker ;;
      *)          dir=$name ;;
    esac
    bin="$bindir/$name"
    if [[ ! -e "$bin" ]]; then
      state=missing
    else
      state=ok
      while IFS= read -r -d '' f; do
        if [[ "$f" -nt "$bin" ]]; then state=stale; break; fi
      done < <(find "$repo/tools/$dir" "$repo/tools/theme" \( -name '*.go' -o -name go.mod -o -name go.sum -o -name '*.tsv' \) -print0 2>/dev/null)
    fi
    printf '%s\t%s\n' "$name" "$state"
  done
}

# runtime_versions REPO — the language runtimes that no updater covers: for each
# one on this Mac its name, the version here, and the version it is held to,
# tab-separated. Reads this Mac alone, with no network.
#   nvm     ~/.nvm, and NVM_VERSION, the release post-install clones
#   node    nvm's default Node, and its major version
#   python  the newest Python here that REPO/.python-version matches, and the
#           newest that pyenv knows, which `brew upgrade pyenv` brings
# One that is absent has no line. topgrade upgrades none of the three: on
# 2026-12-23 Node was three security releases behind, and the nvm that
# post-install cloned had published vulnerabilities (audit 26, DD-1 and DD-2).
runtime_versions() {
  local repo=$1 dir="$HOME/.nvm" pin want have known
  if [[ -s "$dir/nvm.sh" ]]; then
    pin=$(sed -nE 's/^NVM_VERSION="(v[0-9.]+)".*/\1/p' "$repo/scripts/post-install" 2>/dev/null)
    # nvm.sh is not written for set -eu, and the caller may have both on.
    ( set +eu
      export NVM_DIR="$dir"
      # shellcheck source=/dev/null
      . "$dir/nvm.sh" --no-use >/dev/null 2>&1
      printf 'nvm\tv%s\t%s\n' "$(nvm --version 2>/dev/null)" "$pin"
      have=$(nvm version default 2>/dev/null)
      if [[ "$have" =~ ^v([0-9]+)\. ]]; then
        printf 'node\t%s\t%s\n' "$have" "${BASH_REMATCH[1]}"
      fi )
  fi
  homebrew_on_path || true
  want=$(tr -d '[:space:]' < "$repo/.python-version" 2>/dev/null) || want=""
  if [[ -n "$want" ]] && command -v pyenv >/dev/null 2>&1; then
    have=$(pyenv latest "$want" 2>/dev/null) || have=""
    known=$(pyenv latest -k "$want" 2>/dev/null) || known=""
    [[ -z "$have" ]] || printf 'python\t%s\t%s\n' "$have" "$known"
  fi
  return 0
}

# runtime_latest MAJOR — the newest releases of nvm and of Node MAJOR, one line
# each: the name and the version, tab-separated. Asks GitHub and nodejs.org, and
# returns 1 with the reason on stderr when either gives no answer.
runtime_latest() {
  local major=$1 nvm node
  nvm=$(GIT_TERMINAL_PROMPT=0 git ls-remote --tags --refs --sort=-version:refname \
        https://github.com/nvm-sh/nvm.git 'v*' 2>/dev/null \
        | awk -F/ '$NF ~ /^v[0-9]+\.[0-9]+\.[0-9]+$/ && !done { print $NF; done = 1 }') || nvm=""
  [[ -n "$nvm" ]] || { echo "GitHub gave no nvm release" >&2; return 1; }
  node=$(curl -fsS --max-time 15 "https://nodejs.org/dist/latest-v$major.x/SHASUMS256.txt" 2>/dev/null \
        | awk '!done && match($2, /^node-v[0-9]+\.[0-9]+\.[0-9]+/) { print substr($2, 6, RLENGTH - 5); done = 1 }') || node=""
  [[ -n "$node" ]] || { echo "nodejs.org gave no Node $major release" >&2; return 1; }
  printf 'nvm\t%s\nnode\t%s\n' "$nvm" "$node"
}

# MRK_SELF_CHANGING_KEYS — the preference keys an app, or macOS for it, rewrites
# without anyone changing a setting, in any domain: globs for a key's name.
# snapshot-prefs leaves a plist out of its commit when nothing but such keys
# changed, and defaults-watch lists a change to one apart from the settings.
#
# One list, read by both. Until 2026-10-01 each kept its own, and the two had
# parted: defaults-watch lacked the last four names here, so it showed a change
# of versionLastLaunched as a setting (audit 20, X-9). Each adds what is its
# own: snapshot-prefs its per-app keys, PREFS_NOISE there, and defaults-watch
# the toolbar layout, which it only lists apart and never drops.
#
# A key earns a place by changing on its own in the snapshots, not by a guess:
# snapshot-prefs has the count.
# shellcheck disable=SC2034  # read by the scripts that source this file
MRK_SELF_CHANGING_KEYS=(
  # Sparkle's update checks
  'SU*Time' 'SU*Date' 'SUUpdateGroupIdentifier' 'SUUpdateRelaunchingMarker'
  # Where macOS put a window, a split view, a menu bar item or the file panel
  'NSWindow Frame *' 'NSSplitView Subview Frames *' 'NSStatusItem Preferred Position *'
  'NSNav*' 'NSOSP*' '*[wW]indowFrame'
  # Launch counters, and Rogue Amoeba's record of the versions that have run
  'launchCount' '*LaunchCount' '*RunCount'
  'versionHighestLaunched' 'versionLastLaunched'
)

# prefs_source ID — print the domain to hand `defaults export` so that it reads
# the preferences app ID really uses: the path of ~/Library/Preferences/ID.plist
# when that file exists, and otherwise ID itself.
#
# Given a bare ID, defaults reads the copy in the app's sandbox container
# whenever the container holds one. That is right for a sandboxed app and wrong
# for one that has since shipped unsandboxed, because the container outlives
# the build that wrote it. Five of my own apps are in that state, and until
# 2026-09-11 snapshot-prefs saved their abandoned container copies: JustIn's
# with one key where the live file has five, WaxOn's without its settings at
# all. A sandboxed app leaves nothing outside its container for this to prefer:
# its first launch moves ~/Library/Preferences/ID.plist inside (measured with a
# sandboxed test app, 2026-09-11).
prefs_source() {
  local f="$HOME/Library/Preferences/$1.plist"
  if [[ -f "$f" ]]; then
    printf '%s\n' "${f%.plist}"
  else
    printf '%s\n' "$1"
  fi
}

# mrk_container_denied DOMAIN — true when DOMAIN's app keeps its preferences in
# a sandbox container that this process may not read. macOS refuses to list the
# container's Preferences directory ("Operation not permitted"): Mail's to a
# process without Full Disk Access, and other apps' containers to one that also
# lacks permission to get the data of other apps. defaults then reads the
# domain from ~/Library/Preferences, where the app does not look, or finds no
# domain, so such a key reads as absent and such an app as having no
# preferences. defaults.sh asks this before it reads a key, and snapshot-prefs
# before it reads a bare domain (audit 22, Z-1). A domain with no container is
# only a stat; an app that macOS has not asked yet may be asked once whether it
# may read other apps' data. Bash 3.2.
mrk_container_denied() {
  local prefs="$HOME/Library/Containers/$1/Data/Library/Preferences" msg
  [[ -d "$prefs" ]] || return 1
  msg=$(LC_ALL=C ls "$prefs" 2>&1 >/dev/null) && return 1
  [[ "$msg" == *"Operation not permitted"* ]]
}

# picard_settings INI — print Picard's settings from INI with its credentials
# taken out, for snapshot-prefs to keep as history. The output is a record to
# diff, not a file to restore: post-install never reads it.
#
# Kept: [application] (the version that wrote the file), [setting], [profiles]
# and each Picard 3 [plugin.<uuid>]. Dropped: [persist], which holds the OAuth
# tokens beside window geometry and changes every session, and [General] and
# [com], which are macOS's global defaults that Qt copies into the file.
#
# A kept key whose name says it holds a credential has a non-empty value
# replaced with <redacted>, so the diff still shows whether one is set. This
# cannot lean on scan_for_secrets: none of its patterns names fanart.tv's
# client_key, which would have been committed in full.
picard_settings() {
  awk '
    BEGIN { printed = 0 }
    /^\[/ {
      keep = ($0 == "[application]" || $0 == "[setting]" || $0 == "[profiles]" || $0 ~ /^\[plugin\./)
      if (keep) { if (printed) print ""; print; printed = 1 }
      next
    }
    !keep || /^[[:space:]]*$/ { next }
    {
      eq = index($0, "=")
      key = tolower(substr($0, 1, eq - 1))
      if (eq > 1 && substr($0, eq + 1) != "" &&
          key ~ /token|password|passwd|passphrase|secret|apikey|api_key|client_key|oauth|username|email|(^|_)key$/) {
        print substr($0, 1, eq) "<redacted>"
        next
      }
      print
    }' "$1"
}

# ─── mrk-picker descriptions ─────────────────────────────────────────────────
#
# tools/picker/descriptions.tsv holds the one description table, and
# check-picker-desc holds it to the Brewfile in both directions. mrk-picker
# embeds it when it is built. Two things write it: sync, as it adds and prunes,
# and check-picker-desc --fix, for every other way a Brewfile line comes and
# goes — Dipstick's Homebrew window and a hand edit. They share these functions, so a description
# is worded and placed one way.
#
# The table is plain lines, `name<TAB>description`, in byte order of the name,
# with # comments. So a writer needs no parser: an add goes before the first
# name that sorts after it, and a delete drops the line that starts with the
# name and a tab. The table was a Go map literal in tools/picker/main.go until
# 2026-10-18, and these functions were a Python editor followed by gofmt.
#
# The two writers go through a temp file beside the table, named in PICKER_TMP
# so that the caller's EXIT trap can remove it after an interrupt, and move it
# into place only when it is whole.

# brew_describe BREW TABLE KIND:NAME... — look each package up in Homebrew and
# print one record for it: kind, name, section (casks only), why that section,
# description, and 1 when TABLE, the description table, already describes the
# name.
#
# Fields are split by the unit separator rather than a tab: bash's `read` folds
# a run of tabs into one, so an empty field would shift the rest.
#
#   - The description is Homebrew's own `desc`. A cask whose token does not
#     name the product gets its display name in front ("GitHub Desktop — …"),
#     as the hand-written entries do.
#   - A cask's section is the category its app declares, LSApplicationCategoryType
#     in the Info.plist, mapped onto the Brewfile's `## Casks - X` names. An app
#     that declares none, or a cask with no app bundle to read, gets Utilities.
#     Only sync files entries; check-picker-desc --fix reads the description.
brew_describe() {
  python3 - "$@" <<'PYEOF'
import json, os, plistlib, re, subprocess, sys

brew, table = sys.argv[1], sys.argv[2]
pkgs = [a.split(':', 1) for a in sys.argv[3:]]

# LSApplicationCategoryType, without its public.app-category. prefix, to the
# Brewfile section a cask declaring it goes to. Names stay short enough for
# mrk-picker's category pane, and free of " & " and " / ", which its
# categoryName() reads as qualifiers to cut. Two merges: music is Audio,
# because the apps here record and route sound rather than play songs, and
# business joins social-networking as Communication, because the business apps
# here are Slack and Zoom.
SECTIONS = {
    'business': 'Communication',
    'developer-tools': 'Developer Tools',
    'education': 'Education',
    'entertainment': 'Entertainment',
    'finance': 'Finance',
    'games': 'Games',
    'graphics-design': 'Graphics',
    'healthcare-fitness': 'Health',
    'lifestyle': 'Lifestyle',
    'medical': 'Medical',
    'music': 'Audio',
    'news': 'News',
    'photography': 'Photography',
    'productivity': 'Productivity',
    'reference': 'Reference',
    'social-networking': 'Communication',
    'sports': 'Sports',
    'travel': 'Travel',
    'utilities': 'Utilities',
    'video': 'Video',
    'weather': 'Weather',
}
FALLBACK = 'Utilities'
# Homebrew's default appdir, and the one HOMEBREW_CASK_OPTS most often names.
APP_DIRS = ['/Applications', os.path.expanduser('~/Applications')]
PREFIX = 'public.app-category.'

described = {line.split('\t', 1)[0] for line in open(table, encoding='utf-8')
             if line.strip() and not line.startswith('#')} if os.path.isfile(table) else set()

def norm(s):
    return re.sub(r'[^a-z0-9]', '', s.lower())

def info(kind, name):
    try:
        r = subprocess.run([brew, 'info', '--json=v2', '--' + kind, name],
                           stdin=subprocess.DEVNULL, capture_output=True, text=True)
        data = json.loads(r.stdout) if r.returncode == 0 else {}
    except (OSError, ValueError):
        data = {}
    items = data.get('formulae' if kind == 'formula' else 'casks') or []
    return items[0] if items and isinstance(items[0], dict) else None

def app_bundles(item):
    """The .app names a cask installs: each app artifact's target, or its
    source when it has none; then each display name, which finds the app a
    pkg installer puts in /Applications without declaring it."""
    names = []
    for art in item.get('artifacts') or []:
        args = art.get('app') if isinstance(art, dict) else None
        if not args or not isinstance(args[0], str):
            continue
        opts = args[1] if len(args) > 1 and isinstance(args[1], dict) else {}
        names.append(os.path.basename(str(opts.get('target') or args[0]).rstrip('/')))
    names += [n + '.app' for n in item.get('name') or [] if isinstance(n, str)]
    return list(dict.fromkeys(names))

def section_for(item):
    for app in app_bundles(item):
        for d in APP_DIRS:
            plist = os.path.join(d, app, 'Contents', 'Info.plist')
            if not os.path.isfile(plist):
                continue
            try:
                with open(plist, 'rb') as f:
                    declared = plistlib.load(f).get('LSApplicationCategoryType')
            except Exception:
                return FALLBACK, f'{app} has an Info.plist that cannot be read'
            if not isinstance(declared, str) or not declared.strip():
                return FALLBACK, f'{app} declares no category'
            declared = declared.strip()
            key = declared.lower()
            key = key[len(PREFIX):] if key.startswith(PREFIX) else key
            if key.endswith('-games'):
                key = 'games'
            if key in SECTIONS:
                return SECTIONS[key], f'{app} declares {declared}'
            return FALLBACK, f'{app} declares {declared}, which maps to no section'
    return FALLBACK, 'no installed app bundle to read'

def describe(kind, name, item):
    desc = ' '.join(str(item.get('desc') or '').split())
    if not desc:
        return ''
    if kind == 'cask':
        display = next((n for n in item.get('name') or [] if isinstance(n, str) and n.strip()), '')
        token = name.rsplit('/', 1)[-1]
        if display and norm(display) != norm(token) and norm(display) not in norm(desc):
            desc = f'{display.strip()} — {desc}'
    return desc

for kind, name in pkgs:
    item = info(kind, name)
    section = reason = desc = ''
    if item is None:
        reason = 'Homebrew has no record of it'
        if kind == 'cask':
            section = FALLBACK
    else:
        desc = describe(kind, name, item)
        if kind == 'cask':
            section, reason = section_for(item)
    fields = [kind, name, section, reason, desc, '1' if name in described else '0']
    print('\x1f'.join(f.replace('\x1f', ' ').replace('\n', ' ') for f in fields))
PYEOF
}

# picker_add_descriptions TABLE FILE — add the descriptions FILE holds, as
# `name<TAB>description` lines like the table's own. A name the table already
# has is left as it is, so a description reworded by hand sticks; a line with
# no description is skipped, and of a name given twice the first is kept. Each
# new line goes before the first name that sorts after it, so the table stays
# in byte order. Control characters are dropped from a description, which
# keeps a stray tab from splitting it.
picker_add_descriptions() {
  local table=$1 adds=$2
  PICKER_TMP="$(mktemp "${table%/*}/.descriptions.tsv.XXXXXX")"
  if ! LC_ALL=C awk -v adds="$adds" '
    function name_of(line) { return substr(line, 1, index(line, "\t") - 1) }
    function entry(line)   { return line !~ /^#/ && index(line, "\t") > 1 }
    BEGIN {
      while ((getline line < ARGV[1]) > 0) if (entry(line)) have[name_of(line)] = 1
      close(ARGV[1])
      while ((r = (getline line < adds)) > 0) {
        if (!entry(line)) continue
        name = name_of(line); desc = substr(line, length(name) + 2)
        gsub(/[[:cntrl:]]/, "", desc)
        if (desc == "" || name in have) continue
        have[name] = 1
        # An insertion sort: an add brings a handful of names.
        for (i = ++n; i > 1 && qn[i - 1] > name; i--) { qn[i] = qn[i - 1]; qd[i] = qd[i - 1] }
        qn[i] = name; qd[i] = desc
      }
      if (r < 0) exit 1
    }
    entry($0) { while (j < n && qn[j + 1] < name_of($0)) { j++; print qn[j] "\t" qd[j] } }
    { print }
    END { while (j < n) { j++; print qn[j] "\t" qd[j] } }' "$table" > "$PICKER_TMP"; then
    err "Could not add to tools/picker/descriptions.tsv — left it unchanged."
    rm -f "$PICKER_TMP"; PICKER_TMP=""
    return 1
  fi
  _picker_replace "$table"
}

# picker_remove_descriptions TABLE NAME... — delete the description lines for
# the names given.
#
# awk rather than sed because a package name is not a regex: python@3.12 would
# otherwise match python@3-12. The name is the text before the first tab, and
# the comparison is exact.
picker_remove_descriptions() {
  local table=$1; shift
  PICKER_TMP="$(mktemp "${table%/*}/.descriptions.tsv.XXXXXX")"
  DROP_NAMES="$(printf '%s\n' "$@")" LC_ALL=C awk -F'\t' '
    BEGIN { n = split(ENVIRON["DROP_NAMES"], a, "\n"); for (i = 1; i <= n; i++) drop[a[i]] = 1 }
    !/^#/ && NF > 1 && ($1 in drop) { next }
    { print }' "$table" > "$PICKER_TMP"

  # Lines as awk counts them, not newlines as wc -l does: a last line with no
  # newline is a line, and awk's print gives it one. Until 2026-10-28 the
  # count came out one short for such a table, and every delete was refused
  # (audit 22, Z-9).
  local want got
  want=$(( $(awk 'END { print NR }' "$table") - $# ))
  got=$(awk 'END { print NR }' "$PICKER_TMP")
  if (( got != want )); then
    err "Expected $want lines in tools/picker/descriptions.tsv after removing $#, got $got — left it unchanged."
    rm -f "$PICKER_TMP"; PICKER_TMP=""
    return 1
  fi
  _picker_replace "$table"
}

# _picker_replace TABLE — move PICKER_TMP over TABLE, with the table's mode:
# mktemp makes the file 0600.
_picker_replace() {
  chmod 644 "$PICKER_TMP"
  mv "$PICKER_TMP" "$1"
  PICKER_TMP=""
}

# picker_desc_fix REPO [--dry-run] — for mrk-push and pushall, before they stage:
# when REPO's check-picker-desc fails, run it again with --fix, so the
# descriptions go into the commit that is about to be made. Silent when the
# check passes.
#
# sync describes each package it adds and deletes the description of each one
# it prunes. Barkeep adds and removes Brewfile lines and writes no description,
# and neither does a hand edit, so each of those turned CI red until someone
# wrote the description by hand. Every change to ~/mrk reaches GitHub through
# mrk-push or pushall, so the push is where all three can be caught.
#
# The trigger is the check failing, not the Brewfile having changed. The first
# version ran --fix only when the Brewfile differed from HEAD, so a Brewfile
# committed some other way — a plain `git commit` after a Barkeep session —
# reached GitHub undescribed, and nothing at push time looked. The check reads
# two files and calls nothing, about 50 ms, so it runs on every push; Homebrew
# is asked only when there is something to describe.
#
# A dry run shows what the check finds and changes nothing. What --fix cannot
# settle — a package Homebrew has no description for — is warned about and the
# commit goes ahead: holding back every other change would not make CI green.
picker_desc_fix() {
  local repo=$1 dry=${2:-}
  local check="$repo/scripts/check-picker-desc"
  [[ -x "$check" ]] || return 0
  "$check" >/dev/null 2>&1 && return 0
  if [[ "$dry" == --dry-run ]]; then
    "$check" || true
    info "A real run runs check-picker-desc --fix before it stages."
    return 0
  fi
  "$check" --fix && return 0
  warn "check-picker-desc still fails, for the reason above. The commit goes ahead, and CI will fail until that is fixed."
  return 0
}
