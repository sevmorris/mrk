# CLAUDE.md

Guidance for Claude Code (claude.ai/code) when working in this repository.

This file exists for one thing: **three documents describe this repository, and none of
them update themselves.** Two live here — `docs/manual.md` and BIN-1 — and one lives in
`sevmorris/sevmac`. For the wider picture — the sibling app repos, the shared-file
conventions, the release scripts — see `assets/CLAUDE.md`, which is symlinked to
`~/Projects/CLAUDE.md` and loads when you work there.

## Downstream documentation: sevmac

sevmac is a separate public repo publishing two hand-written pages to
[sevmorris.github.io/sevmac](https://sevmorris.github.io/sevmac/):

- **SMAC-1** (`docs/index.html`) — the narrative guide: new-machine walkthrough, Brewfile
  and preferences workflows, the migration checklist, troubleshooting. Also covers
  Dipstick's Homebrew window and Magic Backup Machine, which this repo does not own.
- **SMAC-2** (`docs/daily.html`) — the day-to-day command card.

Hand-written HTML, `.nojekyll`, no build step. Pushing publishes in under a minute.

### When a change here needs a sevmac change

Check sevmac in the same session as any of these:

| Change in mrk | What to update in sevmac |
|---|---|
| A command added to or removed from `bin/` or `scripts/` | Table 2.7-2 in SMAC-1 |
| A Make target added or removed | Table 2.7-1 in SMAC-1 |
| A change to the install phases, or their order | SMAC-1 §2.2 New Machine Setup |
| Anything affecting what moves between machines | SMAC-1 §2.6 Migration Checklist |
| A change to a daily-driver command (`sync`, `snapshot-prefs`, `pushall`, `mrk-push`, `update-full`, `status`, `mrk-menu`) | SMAC-2 |
| A change to what mrk does with the Brewfile edits of Dipstick's Homebrew window (picker descriptions, the line shape mrk accepts) | SMAC-1 §3.3 Dipstick Homebrew Window — Interface & Usage |
| A LaunchAgent added, removed or rescheduled | SMAC-2 Table B-1, and SMAC-1 §2.2 "What Phase 3 does" |
| A change to what `mrk-status` checks | SMAC-2 §E, and SMAC-1 §2.8 |

## In-repo documentation: manual.md

`docs/manual.md` is this repository's own manual, and it is load-bearing in two ways
that make it easy to mistake for a stray duplicate and delete:

- It is the README's first link.
- `docs/index.html` — the Pages site at [sevmorris.github.io/mrk](https://sevmorris.github.io/mrk/)
  — is a redirect to it.

No script writes to it. It links to `config/login-items.txt` and does not copy the list:
until 2026-10-29 `sync-login-items` rewrote a sentence naming the tracked apps, and
`--manual` repaired it (audit 22, D-3). Keep it that way — a list copied into the manual
is a list that goes stale.

It covers the same ground as SMAC-1 — overview, the three phases, the migration checklist,
the new-machine walkthrough, troubleshooting — so a change that needs SMAC-1 almost always
needs manual.md too. That overlap is the reason this section exists: on 2026-09-10 three
sentences in manual.md were left stale in a single day, and two of them had been corrected
in BIN-1 or SMAC-1 the same afternoon.

| Change in mrk | What to update in manual.md |
|---|---|
| Anything in the table above that touches SMAC-1 | the matching section here |
| A change to what a phase does | §How It Works — The Three Phases |
| Anything affecting what moves between machines | §How to prepare for a new machine |
| A destructive command gaining or losing a safeguard | its section, and the Caution beside it |
| A LaunchAgent added or removed | §Phase 3, and the `make uninstall` and `nuke-mrk` rows. In BIN-1: §2.13 mrk-post-install, §2.15 mrk-uninstall and §1.1 nuke-mrk |
| A Dipstick release that changes what it runs, or where | README §Companion apps, and the manual's section on that app. In BIN-1: the mrk-contract entry, when the app reads mrk-contract differently. In sevmac: SMAC-1 Table 2.7-2 and SMAC-2, where they describe the app. `assets/CLAUDE.md` records the release, and is not enough on its own (audit 24, BB-1) |
| A change to how Brewfile edits get their picker descriptions (`sync`, `check-picker-desc --fix`, `mrk-push`, `pushall`) | §How to keep the Brewfile current |

**Do not re-document flags in sevmac.** Flags, exit codes and per-command behaviour live
in BIN-1 (`docs/bin/mrk-usage.html`), which ships from this repo and is updated in the
same commit as the code. SMAC-1 links into BIN-1 by anchor; every command in `bin/` and
`scripts/` has one. Keeping a second copy of a flag list is what produced the drift this
split was made to stop.

**The check runs both ways.** Where the two pages describe the same behaviour, correcting
one means reading the other in the same session. On 2026-09-10 SMAC-1's description of the
mrk-status dashboard was sharpened — eight checks, with Backups appearing fifth only when a
backup exists — and BIN-1, which documents the same panel from inside this repo, was left
saying "nine checks" with Backups as a permanent member. The downstream page was right and
the upstream one was wrong, which is the opposite of the direction this file was written to
guard, and is exactly why the check cannot be one-directional.

### Why this note exists

`snapshot-keys` and `restore-keys` landed here on 2026-08-29. sevmac's migration
checklist — the page whose whole job is to stop you wiping a Mac before you have saved
what cannot be recovered — did not mention them for two days. Following it would have
lost the Developer ID signing key, which Apple cannot reissue. The gap was found in the
2026-08-31 audit and closed; see `audit/13-audit-2026-08-31.md`.

## When this Mac moves to a new major macOS

An upgrade is not a commit, so neither table above sees it. In the same session as the
upgrade, or the first one after it:

| Where | What to change |
|---|---|
| `.github/workflows/ci.yml` | The `checks` legs: one on the macOS this Mac runs (GitHub's GA label when there is one, else its preview label) and one on the newest GA image |
| `docs/manual.md` §Prerequisites | The macOS that mrk is developed and tested on |
| MRK-1 (`docs/defaults/index.html`) | DEVELOPED ON in the header |
| SMAC-1 and SMAC-2 | The SYSTEM cell in each header |
| The manual, BIN-1, `macos-updates --help`, `update-full --help`, SMAC-1 Tables 2.7-1 and 2.7-2, SMAC-2's update-full caution | The example of a major upgrade that mrk never installs: the installed version to the next one |

Then audit the Mac, as audit 25 (`audit/25-audit-2026-11-25.md`) did for macOS 27: the
`--check` modes, the state an upgrade can reset, and the OS commands mrk parses. On
2026-11-20 this Mac moved to macOS 27, and five days later CI still ran macOS 26 and four
pages still named it, although `ci.yml` carried a comment that asked for the change.

## How to write them

New and changed text in BIN-1 and `docs/manual.md` follows `docs/STE-CONVERSION.md`: a
reduced Simplified Technical English with short sentences, simple tenses, and one word
for one meaning, with a glossary and the checks to run. The older text stays as it is
(audit 20, X-15). The record does not cover sevmac.

The same record has the rule for history: **describe what a command does now.** Do not
add an "Until 2026-…, it did X" sentence to BIN-1 or the manual. The commit message and
`audit/` keep that record (audit 21, D-2).
