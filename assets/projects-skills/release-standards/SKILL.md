---
name: release-standards
description: Keep the release machinery in ~/Projects consistent across the app repos, and cut releases the standard way. Each app has its own copy of release.sh, so a guard added in one repo — a preflight check, an atomic push, a curated-notes gate, a cleanup trap — reaches the others only by hand. Use this whenever releasing any of these apps (./release.sh), after changing one repo's release.sh, when a release fails part-way or leaves a stranded version bump, when asked to bring a project "up to standard" or check the release scripts, and when adding a new app that will publish DMGs. Also use it when a published release looks wrong — missing installer window, notes that are a bare commit list, a tag with no release behind it.
---

# Release standards (~/Projects)

These are separate repos, not a monorepo, and each carries its own
`release.sh`. Every guard in them was added after something went wrong once:
the scripts are the written-down form of that. The failure mode this skill
exists to prevent is a lesson staying in the repo where it was learned —
WaxOnWaxOff gaining a check in July that ClipHack still lacked in September,
and hitting the same wall.

`WaxOnWaxOff/release.sh` is the reference. When porting, take its comment too:
each one names the failure the guard prevents, and that is what stops the next
reader deleting it as noise.

## 1. Survey first

Read-only, a few seconds:

```bash
bash ~/Projects/.claude/skills/release-standards/scripts/audit.sh
bash ~/Projects/.claude/skills/release-standards/scripts/audit.sh -v   # plus per-repo tag and notes state
```

It finds every `release.sh` under `~/Projects` by searching, so a new app
appears without editing anything. It prints a guard-by-repo matrix, the
missing ones as a list, and the repo state a release would trip over.

## 2. The guards, and what each one is for

| Guard | Prevents | Applies to |
|---|---|---|
| `notes-gate` | Publishing a bare commit list where a written changelog entry exists. ClipHack 1.25.5 shipped that way. | every app |
| `ci-gate` | Releasing a commit CI has already failed. The script asks GitHub for the run of `.github/workflows/ci.yml` on `HEAD` (the newest, if a push and a pull request both ran) and stops if it failed, or if a job of an unfinished or cancelled run did, at the end of preflight, before the tests, the version bump and notarization. It filters by the workflow's path, not its name: an unfiltered query also returns the Pages deployment run, which is green on commits where CI is red, as on Transcoder's ccb95bd. It cannot vouch for the bump and docs commits the script makes later, which CI sees only after the push. `--allow-red-ci` is the override. **It never waits for CI**, by the owner's decision, for ClipHack on 2026-12-23 and for every app on 2026-12-24, when runs were spending 45 to 75 minutes, or a whole night, in GitHub's queue. It warns and goes on when there is no result yet, and when GitHub marked the run failed only because it had no runner for a job (cancelled, no runner, no steps). Until then an unfinished run stopped the release too. Don't put the wait back in. What it gives up is the older macOS versions and Intel, which only CI covers, so look at the run on `main` after the release. The block is the same in every script, apart from the name of the repository variable; change them together. WaxOnWaxOff had it from 2026-07-25; the other eight got it on 2026-12-05, after Barkeep 1.19.3 went out with nothing asking about CI. Magic Backup Machine has no CI: its script stops instead if a `ci.yml` appears, until the gate is ported. | apps with a CI workflow |
| `notary` | Discovering a missing keychain profile after a clean build. A profile cannot be exported, so every new Mac hits this. | every app |
| `notary-lock` | A locked screen reported as a missing profile. notarytool's credentials live in the data-protection keychain, which locks with the screen; on 2026-09-24 a 4 a.m. release went looking for a profile that was there all along. | every app |
| `py3-subproc` | dmgbuild importing fine and then segfaulting on its first subprocess, shipping an unstyled DMG. | dmgbuild only |
| `main-only` | Publishing unmerged code as "latest" from a work branch. Work reaches main when the owner merges it, and no other guard asks which branch a release comes from; a branch that merely tracks main would push its own commits straight onto it. Both the branch checked out and the branch pushed to must be main. | every app |
| `head-guard` | A release committing onto, and pushing, whatever HEAD has become since preflight. `main-only` asks about the branch once, and notarizing takes minutes. On 2026-12-10, while ClipHack 1.34.6 was notarizing, another session ran `git switch -c` in the clone: the release commits went onto the new branch, and its HEAD was pushed to main with the tag. That branch had no commits of its own, so main got only the release commits; any work on it would have gone too. Preflight records the starting commit, and `assert_head_unmoved` runs before the version bump, before each commit and before the tag and push. It stops, saying what moved, unless HEAD is still on main at the starting commit plus the script's own commits (each noted by `record_release_commit`). The tag and the push then name that commit by SHA, `"${RELEASE_HEAD}:refs/heads/$BRANCH"`, not HEAD; since `push -u` sets no upstream from a SHA, a clone with none gets it set after the push. Each commit also names its files (`git commit -m … -- <paths>`) and stages nothing first. A bare `git commit` takes the whole index, so a change someone else had staged would ride into a release commit and on to main; named paths leave it staged. It also mends the revert: after a `git add`, a failed commit left the bump staged, and the EXIT trap's `git checkout --`, which restores from the index, put the bump straight back. WaxOnWaxOff, ClipHack and KeyVault check right before each commit, since their EXIT trap puts the uncommitted bump back. The other six trap nothing of the kind, so their check comes before the step's first edit, and a stop never strands one. The audit checks placement as well as presence: every commit checked, recorded and path-limited, the push checked after the last commit, and the tag and push naming `$RELEASE_HEAD`. Added 2026-12-10. | every app |
| `remote-tags` | A clone that never saw a release passing a local-only tag check, then being refused after notarizing. | every app |
| `ancestry` | A remote branch ahead of HEAD failing the push *after* the build. | every app |
| `atomic-push` | A refused tag leaving the release commit on main with nothing tagging it. | every app |
| `dmg-verify` | Shipping a disk image with no installer window, undetected. | dmgbuild only |
| `dmg-signed` | A disk image that spctl reports as `no usable signature` despite a valid stapled ticket, because only the app inside it was ever signed. | every app |
| `app-stapled` | An app that loses its notarization the moment it is dragged out of the DMG, because only the image was stapled. Gatekeeper then has to ask Apple on first launch, which fails with no network. Also verifies the ticket on the shipped copy, not the build product. | every app |
| `generic-dest` | xcodebuild silently building one architecture. | Xcode apps; PasswordGen and Dipstick build with `swift build` and check the binary's architecture instead |
| `v-tag-filter` | A dependency or checkpoint tag being read as the previous release and truncating the notes. | every app |
| `exit-trap` / `signal-trap` | A failed *or interrupted* release stranding a version bump in the working tree. zsh does not run an EXIT trap on a signal. | every app |
| `posix-traps` | A command failing inside a function under `set -e` and exiting without running the EXIT trap at all. zsh puts a top-level EXIT trap aside on entering any function, and errexit exits from there without putting it back. An explicit `exit`, as in `fail`, does unwind and run it, which is why this hid. On 2026-11-14 a failing test inside `release_cloud_run_unit_tests` left DoublEnder's `project.pbxproj` with 34 Cloud references and nothing put it back; in a release the same failure strands the build-number bump. `setopt POSIX_TRAPS` makes the trap the shell's. zsh reads the option when the trap is set, so the audit checks that it comes first. No `release.sh` runs a step inside a function today, so there it covers the first helper that does. Added 2026-11-14. | every app |
| `shared-files` | Byte-identical files drifting between repos. The siblings are looked for beside the repo's main checkout, so a release from a worktree compares too: on 2026-09-24 one looked beside the worktree, compared nothing, and still reported the files in sync. Comparing nothing now fails when siblings are checked out, and only warns in a lone clone. | repos with siblings |
| `tests` | Releasing a build whose tests never ran with the Xcode that built it. CI pins Xcode 26.3, and its `xcode-27` leg is a preview with no uptime promise; this runs the suite on the release Mac, before the version bump, so a failure leaves nothing to undo. Until 2026-10-04 only FilmStrip and Magic Backup Machine did. PasswordGen and Dipstick, the Swift packages, run `swift test`. `--skip-tests` is the emergency override. | apps with a test target |
| `min-macos` | The in-app updater offering a release to a Mac below its minimum macOS, so the user drags in an app that will not open over the one that works. The script reads `LSMinimumSystemVersion` from the built app, stops before notarizing if it is missing, and ends the notes with a "Requires macOS" line and a `<!-- minimum-macos: X -->` marker, which the updaters read and GitHub does not render. Added 2026-10-04 ahead of the move to macOS 15. DoublEnder Cloud carries the same as `minimumSystemVersion` in its update manifest. | every app |
| `last-per-os` | Pruning deleting the last release a Mac on an older macOS can run, and with it the download the docs and release notes send those users to. Pruning keeps the newest N pages, so WaxOnWaxOff 2.14.1, the last for macOS 14, would have gone ten releases later. The script reads each release's minimum-macos marker and never prunes the newest release for each minimum. Added 2026-10-04. | every app |
| `prune-proof` | Pruning with nothing protected. The query behind `last-per-os` ended in `|| true`, so a failed one (no network, a rate limit, an expired token) came back as an empty list and every older page was pruned, the last release for each older macOS included. ClipHack v1.27.1, the last build for macOS 14, lost its page this way or some way nobody could reconstruct. The answer now has to prove itself: the release just published always carries the marker, so it must be in the list. The query gets three tries a few seconds apart, and without that proof nothing is pruned that run. Added 2026-11-10. | every app |

`n/a` in the matrix means the guard has nothing to protect: a script building a
plain image with `hdiutil create` has no dmgbuild to crash and no installer
window to check. No app does that now. Barkeep moved to the shared dmgbuild
settings on 2026-09-27, and PasswordGen on 2026-10-04, when `release.sh`
replaced its `distribute.sh`; a new app should start there, not with
`hdiutil create`, as Dipstick did on 2026-10-18. Three retired apps are
archived and have no clone here any more, so they do not appear: WireHack
(2026-09-23, superseded by ClipHack), Gearbox (2026-10-24, when Dipstick took in
its panes) and Barkeep (retired and archived on 2026-12-06, when Dipstick 0.17
took in its window as the Homebrew window).

DoublEnder Cloud has a row of its own: it is released by
`scripts/release-cloud-lib.sh` and `release-cloud-from-local.sh` in DoublEnder's
private overlay, not by a `release.sh`, so the search for those never found it.
Until 2026-10-04 its DMG went out unsigned and its app unstapled, the two things
`dmg-signed` and `app-stapled` exist to catch. The guards about tags, pushes,
notes and GitHub release pages are n/a for it, as is `ci-gate`, since no CI
builds the private overlay. `exit-trap`, `tests` and `min-macos` look for the
Cloud scripts' own form of each. `signal-trap` looks
for `release.sh`'s form, which the Cloud scripts took on 2026-11-14: their
restore used to be the INT and TERM trap too, so Ctrl-C restored twice and
exited 253. Their restore also returns rather than calling `exit`, because after
a signal zsh gives an EXIT trap `$?` = -2.
`posix-traps` checks both overlay scripts that trap EXIT,
`release-cloud-from-local.sh` and `verify-cloud.sh`. Almost every step they
take is a function in `release-cloud-lib.sh`, so without it the trap is skipped
by nearly any failure.

## 3. Cutting a release

0. **Check the vendored pins first**:
   `bash ~/.claude/skills/dependency-updates/scripts/check.sh`. A release is the
   only way a new yt-dlp or FFmpeg reaches anyone, and ClipHack 1.25.7 went out
   with a yt-dlp two releases old because nobody looked. If a pin is behind,
   update it first, following the `dependency-updates` skill.
1. **Write the changelog entry first**, then `release-notes/v<version>.md` with
   the same prose. The gate refuses to release without it. Reaching for
   `--generated-notes` should feel like a decision, because it is one.
2. Commit and push everything. There is no need to wait for CI: every script
   with a CI workflow checks the `ci.yml` run on `HEAD` and stops only if it has
   already failed; `--allow-red-ci` overrides that. Look at the run on `main`
   after the release. Every script then runs the test suite itself, with this
   Mac's Xcode, before the version bump; `--skip-tests` is for an emergency only.
3. Run it under `caffeinate`, because notarization is long and a sleeping Mac
   fails it:

   ```bash
   caffeinate -dis ./release.sh <version>
   ```

4. **Verify what was published, not what was built.** Download the DMG from the
   release page, mount it, and check the installer window (`.DS_Store` plus
   `.background.*`), the app's version, `spctl -a -vvv` on the app, the stapled
   ticket, and that any bundled binaries run. The 2026-09-16 releases passed
   every build-time check and were still broken.

## 4. After changing one repo's release.sh

Port it the same day. Re-run the audit; anything that turns from `yes` to `--`
in another repo is the work. If the change is to a file carrying the
"Shared verbatim across the sibling app repos" marker, every copy must move
together or the next release fails preflight in every repo.

Then update `~/Projects/CLAUDE.md` if the change is a new convention rather
than a new guard — the release-preflight bullet there is what a session reads
before it reaches this skill.

## 5. Things that are true here and surprise people

- **The scripts are zsh**, so `shellcheck` cannot analyse them. Use `zsh -n`.
- **An EXIT trap belongs to the function it is in**, not to the script, unless
  `POSIX_TRAPS` is set before the trap. Without the option, zsh sets a
  top-level trap aside while any function runs, so a command failing there
  under `set -e` exits without running it. That includes `$(…)` assigned to a
  variable, a failing pipeline under `pipefail`, and a function in a sourced
  file. Seen in zsh 5.9 (`/bin/zsh`) and 5.9.2 (Homebrew), and upstream's
  `starttrapscope()` still does it. The other fixes that look plausible don't
  work: `TRAPEXIT` and `zshexit` are skipped in the same way, and so are
  `ERR_RETURN`, `{ … } always { … }` and a ZERR trap that calls `exit`. A
  `TRAPEXIT` set with `POSIX_TRAPS` does run, but in every subshell too, a
  `$(…)` included, so keep the trap a string (`trap cleanup EXIT`), which
  subshells drop. The option has two side effects. A function that sets its own
  `trap … EXIT` replaces the script's, and `trap - EXIT` inside a function
  clears it for the whole script. No script here does either, and a new one
  shouldn't. The repro is four lines, `set -euo pipefail`,
  `trap 'echo ran' EXIT`, `f() { false }` and `f`, and it prints nothing.
- **`"$VAR:refs/…"` is not what it looks like in zsh.** A colon after a bare
  parameter starts a modifier, so `"$SHA:refs/heads/main"` applies `:r` (strip
  an extension) and pushes `<sha>efs/heads/main`, which git refuses. Brace it:
  `"${RELEASE_HEAD}:refs/heads/$BRANCH"`, as the head-guard push does.
- **Glob qualifiers** (`"$MOUNT"/.DS_Store(N)`) work in the scripts because
  non-interactive zsh has `bare_glob_qual` on by default. An interactive shell
  here has it off, so the same line pasted into a terminal fails with
  "no matches found". That is the shell, not the script.
- **The user's gitconfig sets `color.ui = auto` alone**, so git writes no colour
  into a pipe. Anything parsing git output still passes `--no-color`, because
  another gitconfig can force colour. Note
  that `git status --no-color` is not valid — `--porcelain` is already
  uncolored.
- **release.sh prunes release pages, never git tags.** A page is a convenience;
  a tag is the record.
- **Homebrew is not a distribution channel for these apps any more.** The
  `doublender` and `waxonwaxoff` casks were deprecated on 2026-09-17 because
  each app checks GitHub for its own updates and the cask's records went stale
  the moment an in-app update was installed. `fl2601` was the one exception, as
  a sandboxed app that cannot check for itself, until Cypher was retired on
  2026-09-23 and its cask deprecated too. Do not add a cask-bump step back to
  any release script.
