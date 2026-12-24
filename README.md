# mrk — personal macOS setup, maintenance and migration

This is my own machine, written down. mrk sets up a Mac from a clean install in three
idempotent phases, keeps it in that state, and carries it to the next one. It is not a
framework and not a starting point — it installs my apps, my login items, my defaults,
and it pulls my private preferences repo.

**Read it, fork it, take the parts you like.** Running it unmodified will configure your
Mac to be mine. See [Adapting it](#adapting-it) if that is not what you want.

**[Full workflow manual →](docs/manual.md)** · **[macOS defaults reference →](https://sevmorris.github.io/mrk/defaults/)** · **[~/bin command reference →](https://sevmorris.github.io/mrk/bin/mrk-usage.html)**

[sevmac](https://sevmorris.github.io/sevmac/) is the companion guide — the same ground written as procedure rather than reference: a new-machine walkthrough, a [migration checklist](https://sevmorris.github.io/sevmac/#mrk-migration) covering the key material `mrk-prefs` deliberately never carries, and a [day-to-day command card](https://sevmorris.github.io/sevmac/daily.html). Like this repo, it documents one machine rather than a general recipe.

## Quick Start

For my machine, on a clean install:

```bash
git clone https://github.com/sevmorris/mrk.git ~/mrk
make -C ~/mrk all
exec zsh
```

On anyone else's, that clones a `mrk-prefs` you cannot read, adds five login items you
did not choose, rearranges the Dock, and installs eleven apps of mine. Fork first — see
[Adapting it](#adapting-it).

## Phases

| Phase | Command | What it does |
|-------|---------|--------------|
| **1 — Setup** | `make setup` | Xcode CLI tools, dotfile symlinks, tool linking, macOS defaults, login shell |
| **2 — Brew** | `make brew` | Installs Homebrew, then interactively selects formulae & casks from `Brewfile` |
| **3 — Post-install** | `make post-install` | App preferences, browser preferences, login items, and four LaunchAgents: the cache clearing at 03:00, `brew update` at 06:00 and the iZotope RX update check at 11:00 |

Run `make all` to execute all three phases at once. On a fresh machine, run them in order. Phase 1 installs Xcode CLI tools and the login shell that later phases depend on, and Phase 3 configures only what Phase 2 has installed: it skips the preferences, login items and settings of any app that is not there yet, and a later Phase 2 does not go back for them. The App Store apps are installed by hand after `make brew` — run `make post-install` again once they are in. On an already-configured machine all phases can be re-run freely in any order.

## Make Targets

**Install**

| Target | Description |
|--------|-------------|
| `make all` | All three phases + build TUI binaries |
| `make install` / `make setup` | Phase 1 only |
| `make setup-dry` | Preview Phase 1 changes without applying |
| `make brew` | Phase 2 only |
| `make post-install` | Phase 3 only |

**Partial phases**

| Target | Description |
|--------|-------------|
| `make dotfiles` | Symlink dotfiles only |
| `make tools` | Link scripts into `~/bin` only |
| `make defaults` | Apply macOS defaults only |
| `make trackpad` | Apply defaults including trackpad gestures |
| `make harden` | Security settings (Touch ID sudo, sleep password, firewall, Mac Analytics, Handoff) plus the quarantine-prompt opt-out |
| `make trim-services` | Disable background launchd agents this Mac does not need (`ARGS=-n` to preview) |
| `make dock` | Populate the Dock from `config/dock.txt` (`ARGS=-n` to preview) |

**Maintenance**

| Target | Description |
|--------|-------------|
| `make sync` | Snapshot installed Homebrew packages into the Brewfile (`ARGS=-c` to commit, `ARGS=--push` to commit and push). Add names to `~/.mrk/sync-ignore` (one per line) to permanently skip them. |
| `make sync-login-items` | Sync system login items into `config/login-items.txt` |
| `make snapshot-prefs` | Export app preferences and push to mrk-prefs |
| `make pull-prefs` | Clone or pull app preferences from mrk-prefs |
| `make update` | Update via topgrade (or brew); `ARGS=--formulae` or `ARGS=--casks` for one kind of Homebrew package |
| `make updates` | Install the macOS updates for the installed version — never a major upgrade (`ARGS=-n` to preview) |

**Diagnostics & tools**

| Target | Description |
|--------|-------------|
| `mrk-menu` | Open the hierarchical tool launcher |
| `make status` | Print the dashboard's panels as text: what is unrecorded, upkeep, Time Machine, the installation (the `status` command opens them in the mrk-status dashboard) |
| `make doctor` | Check `~/bin` is on PATH; `make doctor ARGS=--fix` adds it to `.zshrc` |
| `make build-tools` | Build all Go TUI binaries (mrk-picker + mrk-status + mrk-menu) |
| `make picker` | Build mrk-picker only |
| `make mrk-status` | Build the mrk-status daily dashboard |
| `make mrk-menu` | Build mrk-menu TUI launcher |
| `make uninstall` | Remove the `~/bin` symlinks and the four LaunchAgents, optionally rollback defaults |
| `make fix-exec` | Fix executable permissions on scripts, and prune dead `~/bin` links |

Most targets also exist as bare commands in `~/bin` — `sync`, `snapshot-prefs`, `harden`,
`doctor`, `maintain`, `build-tools`, `trim-services` and the rest. `make setup` creates the
symlinks; the phase scripts take an `mrk-` prefix (`mrk-brew`, `mrk-setup`) so they do not
shadow `brew` or `install`.

## Adapting it

Everything below is mine and will not suit you. The scripts are the interesting part; the
data in them is not.

| What | Where | Why it is personal |
|---|---|---|
| Preferences repo | `PREFS_REPO` in `scripts/lib.sh` | Points at `sevmorris/mrk-prefs`, which is private. `snapshot-prefs` pushes to it and `pull-prefs` clones it in Phase 3. Nothing else works until you repoint it. |
| Packages | `Brewfile` | My formulae and casks, with `##` section headers the sync tooling relies on. |
| Login items | `config/login-items.txt` | The apps that open at login, one path a line. `make sync-login-items` keeps the file in step with System Settings. |
| Snapshotted apps | `config/app-prefs.tsv` | The apps whose preferences `snapshot-prefs` saves and Phase 3 restores, one app a line: domain, plist, app path and name. The Application Support trees I care about are in `scripts/snapshot-prefs`. |
| Dock | `config/dock.txt` | The Dock, left to right, one path a line. `make dock` wipes the Dock before it rebuilds it. |
| macOS defaults | `config/defaults.tsv` | 133 keys, each one a preference of mine, with tabs between the fields. A key that two domains share, as the trackpad keys do, has a line for each domain. `make defaults` writes them, except those that `config/defaults-skip.tsv` lists, and `scripts/defaults.sh --check` compares them with the Mac. Documented in the [defaults reference](https://sevmorris.github.io/mrk/defaults/). |
| My own apps | `config/companion-apps.txt` | Installs eleven apps of mine — Big Louie Browser, ClipHack, Dipstick, DoublEnder, Downlord, FilmStrip, KeyVault, Magic Backup Machine, Perfect Passwords Grabber, Transcoder and WaxOn/WaxOff — one a line, and refuses any app not signed by `GITHUB_APP_TEAM_ID` in `scripts/install-apps`, my Developer ID team. |
| Dotfiles | `dotfiles/` | My shell, aliases and git config. |

`make setup-dry`, `make sync ARGS=-n`, `make dock ARGS=-n` and `make snapshot-keys ARGS=-n` all preview without
writing, which is the cheapest way to see what a phase would do before it does it.

## Philosophy

Setup is split into phases so you can:

- Run Phase 1 on a fresh Mac before Homebrew is even available
- Selectively install only the Homebrew packages you want (Phase 2 is interactive)
- Re-run any phase independently — `make defaults` restarts Finder, Dock, SystemUIServer and ControlCenter to apply changes, which is visible but harmless

mrk's bookkeeping (rollback scripts, backups) lives in `~/.mrk`. Configuration changes are written to their canonical macOS locations — system preferences via `defaults`, app symlinks in `~/bin`, and so on. Rollback scripts are generated automatically for defaults and hardening changes.

## Companion apps

Two native macOS apps ship alongside mrk. `make post-install` installs both from their latest GitHub release.

- **[KeyVault](https://github.com/sevmorris/KeyVault)** — manage SSH keys, GPG keys, API keys, secure notes, and encrypted files. API keys, notes and stored files are KeyVault's own: the API keys and notes live in the login Keychain, the files live encrypted in `~/Library/Application Support/KeyVault/Files`, and all three back up to a passphrase-encrypted OpenPGP archive that plain `gpg` can read. SSH and GPG keys stay in `~/.ssh` and `~/.gnupg` — KeyVault reads and generates them, but never copies the private keys into the Keychain or the archive.
- **[Dipstick](https://github.com/sevmorris/Dipstick)** — the `mrk-status` dashboard in the menu bar, and mrk Settings, a window over mrk's lists in `config/`. The menu bar runs `mrk-status --json`, shows the same four panels, and puts the worst result in its icon. Each fix is a button that runs the fix in `~/mrk`, as `f` does in the dashboard, in Dipstick's own console, where you answer its prompts. A fix that a pane makes (`make snapshot-prefs`, `make sync-login-items ARGS=-c`, `make defaults`, `make trackpad`, `make dock`, `scripts/default-apps --apply`) opens that pane instead. Every other fix runs in the console, the full-screen ones too: `make sync ARGS=--push` and `make brew` show their pickers there, and the mrk-menu button shows mrk-menu. Nothing opens Terminal. The `make sync` fix opens the Homebrew window's Untracked list instead. mrk Settings has four panes: app preferences, macOS defaults, login items and the Dock. Each shows what `snapshot-prefs`, `defaults.sh`, `sync-login-items` or `dock-setup` finds in its check mode, and makes its changes through that script's own options. From Dipstick 0.9 a fifth pane, Commands, lists mrk-menu's commands from `mrk-menu --json`, and runs each one as it is written, in the console. From Dipstick 0.15 a Default Apps pane shows what `default-apps --check` finds, with **Snapshot…** (`default-apps --snapshot`) and **Apply…** (`default-apps --apply`, in the console). From Dipstick 0.17 a Homebrew window (⇧⌘B) shows mrk's Brewfile and adopts packages the Brewfile doesn't track yet: it adds, ignores and prunes through mrk's own `sync`, an add or a prune commits and pushes with `sync --push` while its Commit and Push setting is on, and `brew` commands run in the console. It reads `scripts/mrk-contract` first, so it never passes an option that the checkout lacks. Dipstick does no checks of its own, so the two always agree, and its panes never commit; `mrk-push` and `pushall` do. Gearbox, the app that held those panes before Dipstick 0.4, is retired, and so is Barkeep, the Brewfile app the Homebrew window replaced (Intel Macs and Brewfiles outside mrk keep Barkeep 1.19.3).

The installs are one-shot: post-install skips an app that is already in `/Applications`, so it never overwrites a newer copy. To update, use the app itself, or delete it and re-run the phase.

### Moving keys to a new machine

`make snapshot-keys` bundles `~/.ssh`, `~/.gnupg`, your code-signing identities and DoublEnder's Cloud credentials into one passphrase-encrypted OpenPGP archive; `make restore-keys ARGS=<archive>` puts them back, fixes the permissions, and imports the identities. The Cloud credentials wait in the archive until DoublEnder is cloned, then `make restore-keys ARGS="--projects <archive>"` places them. The Developer ID private key is the one item here with no recovery path — Apple reissues a certificate, but never the key. The archive goes to a path you choose (`~/Desktop` by default) and is pushed nowhere — `mrk-prefs` is a git repo and never carries private keys. `snapshot-keys` refuses to write inside `~/mrk` or `~/.mrk`, since `nuke-mrk` deletes both.

That covers the key *files*. KeyVault's own export covers the secrets KeyVault owns — its API keys and notes, which live in the login Keychain, and the files stored in it, which it keeps encrypted on disk. You need both archives for a complete transfer; neither contains the other's contents.

## License

MIT — Seven Morris

---

*Merged from [mrk1](https://github.com/sevmorris/mrk1) + [mrk2](https://github.com/sevmorris/mrk2).*
