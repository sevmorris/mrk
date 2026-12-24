#!/usr/bin/env bash
# audit.sh — the read-only survey behind a release-standards pass in ~/Projects.
#
# Every release.sh in this collection is a separate copy of the same idea, so a
# lesson learned in one repo reaches the others only by hand. This prints which
# repos carry each guard, which are missing one, and the repo state a release
# would trip over. It changes nothing.
#
# Usage: audit.sh [--verbose] [PROJECTS_DIR]
#   PROJECTS_DIR  where the app repos live (default: $PROJECTS, then ~/Projects)
#   --verbose     also print the local/published version of each app

set -uo pipefail

VERBOSE=0
PROJECTS=""
for arg in "$@"; do
  case "$arg" in
    --verbose|-v) VERBOSE=1 ;;
    -h|--help)    sed -n '2,11p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*)           echo "audit.sh: unknown option: $arg" >&2; exit 2 ;;
    *)            PROJECTS=$arg ;;
  esac
done
PROJECTS=${PROJECTS:-${PROJECTS_DIR:-$HOME/Projects}}
GREP=/usr/bin/grep   # not a shell function or alias, whatever the caller has

[[ -d "$PROJECTS" ]] || { echo "audit.sh: no such directory: $PROJECTS" >&2; exit 1; }

h() { printf '\n== %s\n' "$*"; }

# posix-traps is about order as much as presence. zsh puts a top-level EXIT trap
# aside on entering any function, so a command failing inside one under `set -e`
# exits without running it; `setopt POSIX_TRAPS` makes it the shell's trap, and
# zsh reads the option when the trap is set. So the setopt has to come before
# the first EXIT trap. A `setopt` written after it, or not at all, reads as
# missing.
posix_traps_before_exit_trap() {
  awk '
    !opt && tolower($0) ~ /^[[:space:]]*setopt[[:space:]]+([^#]*[[:space:]])?posix_?traps([[:space:]]|;|$)/ { opt = NR }
    !trp && /^[[:space:]]*trap[[:space:]].*[[:space:]]EXIT([[:space:]]|;|$)/ { trp = NR }
    END { exit !(opt && trp && opt < trp) }
  ' "$1"
}

# head-guard is about placement too. On 2026-12-10, during ClipHack 1.34.6,
# another session ran `git switch -c` in the clone while the release was
# notarizing, and the release commits and that branch's HEAD went to main. So
# every `git commit` the script makes needs an assert_head_unmoved call after
# the commit before it, a record_release_commit straight after it, and the push
# an assert after the last commit; the tag and the push must name
# $RELEASE_HEAD, not HEAD. Each commit must also name its files
# (`git commit -m … -- <paths>`): a bare one takes the whole index, so a
# change someone else had staged would ride along. A guard defined and never
# called, a commit left unchecked, unrecorded or bare, or a push of HEAD reads
# as missing. Lines continued with a backslash are read as one.
head_guard_placed() {
  awk '
    sub(/\\$/, "") { buf = buf $0 " "; next }
    { $0 = buf $0; buf = "" }
    /^[[:space:]]*#/ { next }
    /^[[:space:]]*assert_head_unmoved\(\)/ { def = 1; next }
    /^[[:space:]]*assert_head_unmoved[[:space:]]/ { if (pending) bad = 1; armed = 1; next }
    /^[[:space:]]*record_release_commit[[:space:]]*$/ { pending = 0; next }
    /^[[:space:]]*git[[:space:]]+commit([[:space:]]|$)/ {
      if (!armed || pending || $0 !~ /[[:space:]]--[[:space:]]/) bad = 1
      armed = 0; pending = 1; commits++; next
    }
    /^[[:space:]]*git[[:space:]]+tag[[:space:]]+"\$TAG"/ { if ($0 !~ /RELEASE_HEAD/) bad = 1; next }
    /git[[:space:]]+push[[:space:]].*--atomic/ {
      if (!armed || pending || $0 !~ /RELEASE_HEAD/) bad = 1
      armed = 0; pushes++
    }
    END { exit !(def && commits && pushes && !bad) }
  ' "$1"
}

# Repos with a release.sh, found rather than listed, so a new app appears here
# without editing this script.
REPOS=()
while IFS= read -r f; do REPOS+=("$(dirname "$f")"); done < <(
  find "$PROJECTS" -maxdepth 2 -name release.sh -not -path '*/node_modules/*' | sort
)
(( ${#REPOS[@]} )) || { echo "audit.sh: no release.sh found under $PROJECTS" >&2; exit 1; }

# Each guard: label, and the pattern that proves it is present. Patterns match
# the reference implementation in WaxOnWaxOff; a repo that solves the same
# problem differently will read as missing, which is a prompt to look, not a
# verdict.
GUARDS=(
  "notes-gate|NOTES_FILE"
  "ci-gate|actions/runs?head_sha="
  "notary|NOTARY_PROFILE"
  "notary-lock|screen_locked"
  "py3-subproc|cannot start a subprocess"
  "main-only|Releases are cut from main only"
  "head-guard|assert_head_unmoved"
  "remote-tags|fetch --tags"
  "ancestry|merge-base --is-ancestor"
  "atomic-push|push --atomic"
  "dmg-verify|DS_Store"
  "dmg-signed|timestamp --sign"
  "app-stapled|ditto -c -k"
  "generic-dest|generic/platform=macOS"
  "v-tag-filter|tag --list 'v\[0-9\]"
  "exit-trap|trap cleanup EXIT"
  "signal-trap|trap 'exit 143' TERM"
  "posix-traps|setopt POSIX_TRAPS"
  "shared-files|check-shared"
  "tests|xcodebuild test\|swift test"
  "min-macos|minimum-macos:"
  "last-per-os|PROTECTED_TAGS"
  "prune-proof|no release pages were pruned this time"
)

h "Guards by repo  (yes = present, -- = missing)"
printf '%-24s' "REPO"
for g in "${GUARDS[@]}"; do printf '%-13s' "${g%%|*}"; done
printf '\n'
printf '%.0s-' $(seq 1 $((24 + 13 * ${#GUARDS[@]}))); printf '\n'

MISSING_REPORT=""
for d in "${REPOS[@]}"; do
  name=$(basename "$d")
  # Two guards only mean something for a styled DMG. A script that builds a
  # plain image with `hdiutil create` has no dmgbuild to crash and no installer
  # window to verify, so they are n/a rather than missing.
  styled=0
  $GREP -q -- "dmgbuild" "$d/release.sh" 2>/dev/null && styled=1
  # Shared-file checking only means something for a repo in the sibling set,
  # which is exactly the set that carries scripts/check-shared.sh.
  sibling=0
  [[ -f "$d/scripts/check-shared.sh" ]] && sibling=1
  # Running the tests only means something for a repo that has some. Every app
  # has had a test target since KeyVault's on 2026-10-04; this keeps a new app
  # from showing a gap before it has tests to run.
  hastests=0
  [[ -n $(find "$d" -maxdepth 3 -type d -name '*Tests' -not -path '*/build/*' -not -path '*/.build/*' 2>/dev/null | head -1) ]] && hastests=1
  # generic-dest pins xcodebuild's destination. A Swift package has no xcodebuild
  # to pin: PasswordGen and Dipstick run swift build and check the binary's
  # architecture.
  xcodeproj=0
  [[ -n $(find "$d" -maxdepth 3 -name '*.xcodeproj' -not -path '*/build/*' 2>/dev/null | head -1) ]] && xcodeproj=1
  # ci-gate reads the run of .github/workflows/ci.yml for HEAD, so it only means
  # something for a repo that has that workflow. Magic Backup Machine has no CI;
  # its script stops instead if a ci.yml ever appears without the gate. ClipHack's
  # gate stops on a red run but does not wait for one, by the owner's decision;
  # it asks the same question, so it reads as present.
  hasci=0
  [[ -f "$d/.github/workflows/ci.yml" ]] && hasci=1
  printf '%-24s' "$name"
  for g in "${GUARDS[@]}"; do
    label="${g%%|*}"; pat="${g#*|}"
    if [[ $styled -eq 0 && ( "$label" == "dmg-verify" || "$label" == "py3-subproc" ) ]]; then
      printf '%-13s' "n/a"
    elif [[ $sibling -eq 0 && "$label" == "shared-files" ]]; then
      printf '%-13s' "n/a"
    elif [[ $hastests -eq 0 && "$label" == "tests" ]]; then
      printf '%-13s' "n/a"
    elif [[ $xcodeproj -eq 0 && "$label" == "generic-dest" ]]; then
      printf '%-13s' "n/a"
    elif [[ $hasci -eq 0 && "$label" == "ci-gate" ]]; then
      printf '%-13s' "n/a"
    elif [[ "$label" == "posix-traps" ]]; then
      if posix_traps_before_exit_trap "$d/release.sh"; then
        printf '%-13s' "yes"
      else
        printf '%-13s' "--"
        MISSING_REPORT+="  $name: $label"$'\n'
      fi
    elif [[ "$label" == "head-guard" ]]; then
      if head_guard_placed "$d/release.sh"; then
        printf '%-13s' "yes"
      else
        printf '%-13s' "--"
        MISSING_REPORT+="  $name: $label"$'\n'
      fi
    elif $GREP -q -- "$pat" "$d/release.sh" 2>/dev/null; then
      printf '%-13s' "yes"
    else
      printf '%-13s' "--"
      MISSING_REPORT+="  $name: $label"$'\n'
    fi
  done
  printf '\n'
done

# DoublEnder Cloud is released by two scripts in DoublEnder's private overlay,
# not by a release.sh, so the search above never finds it. That is how its DMG
# went out unsigned and its app unstapled until 2026-10-04, while every
# release.sh had both guards. It gets a row of its own. The guards about tags,
# pushes, release notes and GitHub release pages are n/a: it uploads a DMG and
# a manifest to Cloud Storage. So is ci-gate: no CI builds the private overlay. Three look for the Cloud scripts' own form of the
# same protection; signal-trap takes release.sh's own form, which the Cloud
# scripts adopted on 2026-11-14 (Ctrl-C used to restore twice and exit 253).
CLOUD_LIB="$PROJECTS/DoublEnder/scripts/release-cloud-lib.sh"
CLOUD_RUN="$PROJECTS/DoublEnder/scripts/release-cloud-from-local.sh"
if [[ -f "$CLOUD_LIB" && -f "$CLOUD_RUN" ]]; then
  CLOUD_TEXT=$(cat "$CLOUD_LIB" "$CLOUD_RUN")
  printf '%-24s' "DoublEnder Cloud"
  for g in "${GUARDS[@]}"; do
    label="${g%%|*}"; pat="${g#*|}"
    case "$label" in
      notes-gate|ci-gate|main-only|head-guard|remote-tags|ancestry|atomic-push|v-tag-filter|shared-files|last-per-os|prune-proof)
        printf '%-13s' "n/a"; continue ;;
      exit-trap)   pat="trap release_cloud_restore_on_exit EXIT" ;;
      tests)       pat="release_cloud_run_unit_tests" ;;
      min-macos)   pat="minimumSystemVersion" ;;
      posix-traps)
        # Both scripts that trap EXIT to put the Local project back. Nearly every
        # step they run is a function in release-cloud-lib.sh, and verify-cloud.sh
        # is where the missing option first showed, on 2026-11-14.
        cloud_ok=1
        for f in "$CLOUD_RUN" "$PROJECTS/DoublEnder/scripts/verify-cloud.sh"; do
          [[ -f "$f" ]] || continue
          posix_traps_before_exit_trap "$f" || cloud_ok=0
        done
        if (( cloud_ok )); then
          printf '%-13s' "yes"
        else
          printf '%-13s' "--"
          MISSING_REPORT+="  DoublEnder Cloud: $label"$'\n'
        fi
        continue ;;
    esac
    if $GREP -q -- "$pat" <<<"$CLOUD_TEXT"; then
      printf '%-13s' "yes"
    else
      printf '%-13s' "--"
      MISSING_REPORT+="  DoublEnder Cloud: $label"$'\n'
    fi
  done
  printf '\n'
fi

h "Missing guards, as a list"
if [[ -n "$MISSING_REPORT" ]]; then printf '%s' "$MISSING_REPORT"; else echo "  (none)"; fi

h "Repo state a release would trip over"
for d in "${REPOS[@]}"; do
  name=$(basename "$d")
  cd "$d" 2>/dev/null || continue
  problems=""
  dirty=$(git status --porcelain 2>/dev/null | wc -l | tr -d ' ')
  [[ "$dirty" != "0" ]] && problems+="dirty($dirty) "
  ahead=$(git rev-list --count '@{u}..HEAD' 2>/dev/null || echo "?")
  behind=$(git rev-list --count 'HEAD..@{u}' 2>/dev/null || echo "?")
  [[ "$ahead" != "0" && "$ahead" != "?" ]] && problems+="ahead($ahead) "
  [[ "$behind" != "0" && "$behind" != "?" ]] && problems+="behind($behind) "
  # A release-notes directory is where the gate looks; without one every
  # release needs --generated-notes.
  [[ -d "$d/release-notes" ]] || problems+="no-release-notes-dir "
  if [[ -n "$problems" ]]; then
    printf '  %-24s %s\n' "$name" "$problems"
  elif (( VERBOSE )); then
    printf '  %-24s clean\n' "$name"
  fi
done
(( VERBOSE )) || echo "  (repos not listed are clean and in sync; -v to show them)"

h "Version: local tag vs what the app's own updater would fetch"
if (( VERBOSE )); then
  for d in "${REPOS[@]}"; do
    name=$(basename "$d"); cd "$d" 2>/dev/null || continue
    tag=$(git describe --tags --abbrev=0 --match 'v[0-9]*' 2>/dev/null || echo "-")
    notes="$d/release-notes/${tag}.md"
    printf '  %-24s tag %-12s curated notes %s\n' "$name" "$tag" \
      "$( [[ -f "$notes" ]] && echo yes || echo '--' )"
  done
else
  echo "  (-v to show)"
fi

h "Next"
cat <<'TXT'
  Port a missing guard from WaxOnWaxOff's release.sh, which carries the full
  set. Keep the comment that says which failure it prevents — that is what
  stops the next person removing it as noise.
TXT
