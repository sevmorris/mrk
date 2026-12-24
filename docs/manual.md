# mrk — macOS Bootstrap Manual

_How I set up, maintain and migrate my Mac_

[github.com/sevmorris/mrk](https://github.com/sevmorris/mrk)

---

# Overview

**mrk** is a personal macOS bootstrap system. It configures a Mac from a clean installation. mrk manages these items: the shell environment, the dotfiles, the macOS system preferences, the Homebrew packages, the app settings, the login items, and the personal app preferences.

This manual describes one machine: mine. The scripts are general. Every list inside them is a personal choice. This applies to the packages, the login items, the Dock, the preference domains, and the private repository that holds the preference data. Read the manual for the method. Do not run the commands on a different machine before you change those lists. The steps below say "you" because they are the steps I follow.

**Key repositories:**

| Repo | Location | Purpose |
|---|---|---|
| `sevmorris/mrk` | `~/mrk` | Public bootstrap repo |
| `sevmorris/mrk-prefs` | `~/.mrk/preferences/` | Private app preferences |

The two repositories keep the personal preference data out of the public repository. This data includes the iTerm2 profiles and the Raycast settings. The split keeps the data portable between machines.

Keep both repositories current. You can then restore the full setup on a new machine, and you transfer nothing by hand. The repositories are the source of truth.

> **How to adapt mrk for your own use:** This project fits one specific setup — mine. Nothing below is a recommendation for your machine. If you fork it, change each of these. The first one blocks everything else.
>
> 1. Set `PREFS_REPO` in `scripts/lib.sh` to your own private preferences repository. It points at `sevmorris/mrk-prefs`, which you cannot read. `snapshot-prefs` pushes to this repository, and `pull-prefs` clones it in Phase 3.
> 2. Replace the dotfiles in `dotfiles/` with your own.
> 3. Edit the `Brewfile`. Keep the `##` section headers, because the sync tools read them.
> 4. Edit `config/login-items.txt`. It lists the apps that open at login, one path on each line. Also edit `MRK_NOT_AT_LOGIN` in `scripts/lib.sh`. It names the two apps that mrk deletes from the login items.
> 5. Edit `config/app-prefs.tsv`. It lists the apps whose preferences `snapshot-prefs` exports and Phase 3 imports, one app on each line. `snapshot-prefs` also exports every `io.github.sevmorris.*` domain but KeyVault's, as a group.
> 6. Edit `config/dock.txt`. It lists the items of the Dock from left to right, one path on each line. `dock-setup` deletes every item from the Dock before it adds the items in the list.
> 7. Edit `config/defaults.tsv` before you run `make defaults`. The file lists 133 preference keys, and each key is a personal choice. `scripts/defaults.sh` writes them. To keep a key in the file but not write it, list it in `config/defaults-skip.tsv`.
> 8. Edit `config/companion-apps.txt`. It lists my own applications, and a fork wants none of them. Delete the lines, or replace them with yours. Then set `GITHUB_APP_TEAM_ID` in `scripts/install-apps` to your Developer ID team. The installer refuses any app that this team did not sign.
> 9. Edit `config/default-apps.tsv`. It lists the app that opens each file type and URL scheme. Phase 3 asks macOS to set each one.
>
> Use `make setup-dry` and `make sync ARGS=-n` to see the result of a phase before you apply it.

---

# How It Works — The Three Phases

## Phase 1 — Setup (`make setup`)

Script: `scripts/setup`

Phase 1 configures the shell environment. It runs on a new machine or on an existing machine.

It runs under the bash 3.2 that macOS ships, so it needs nothing installed first. Until 2026-09-27 it required Homebrew's bash, and on a Mac without Homebrew it stopped at once with "bash 4+ required".

**What it does:**

- Installs the Xcode Command Line Tools when they are absent.
- Symlinks each file in `dotfiles/` into `$HOME`, except the README, the `*.example` files and `.DS_Store`. It never links a directory. Before it links a dotfile, Phase 1 moves whatever is already there into a timestamped folder in `~/.mrk/backups/`: a file, a folder, or a link that points elsewhere or at nothing. A link that already reaches the same file is only relinked. Until 2026-09-28 a link was replaced with no backup. Until 2026-09-27 it linked whatever was in `dotfiles/`, directories included. Claude Code creates `dotfiles/.claude/` for a session started in that folder, and Phase 1 then moved your real `~/.claude`, with its settings, sessions and memory, into `~/.mrk/backups`.
- Links into `~` only from `~/mrk`, or from the checkout `MRK_ROOT` names. Run from any other checkout, a worktree say, Phase 1 skips the dotfiles and `~/bin` with a warning, and runs its other steps. Until 2026-09-27 it linked `~` into whichever checkout ran it, so removing a worktree left every link dangling, and a new shell started without `.zshrc`.

**Managed dotfiles:**

| File | Purpose |
|---|---|
| `.aliases` | Shell aliases |
| `.gitconfig` | Git configuration |
| `.gitignore_global` | Git's global ignore rules |
| `.hushlogin` | Suppresses "Last login" terminal message |
| `.zprofile` | Zsh login shell profile |
| `.zshenv` | Zsh environment variables |
| `.zshrc` | Zsh interactive shell config |
| `Makefile` | mrk commands available from `~/` |
- Symlinks `scripts/` and `bin/` into `~/bin`, which puts the tools on your PATH.
- Applies the macOS system preferences that `config/defaults.tsv` lists, with `scripts/defaults.sh`. It reads the whole file first. When a line is not one key, it changes nothing.
- Sets zsh as the login shell, registering it in `/etc/shells` first, with sudo. `chsh` refuses a shell that is not listed there and Homebrew does not register its own zsh, so without this the `chsh` failed and the login shell silently stayed `/bin/zsh`.
- Clones oh-my-zsh and two zsh plugins: zsh-autosuggestions and zsh-syntax-highlighting. Phase 1 skips a clone when the directory exists. A failed clone gives a warning, and Phase 1 continues.
- The two plugins are pinned to release tags, because `omz update` does not update a custom plugin, and to the commit each tag names, because a tag can be moved: Phase 1 refuses a tag that no longer names its commit, and installs nothing. To move to a newer plugin release, change the tag and the commit together in `scripts/setup` and delete the plugin directory. oh-my-zsh itself is not pinned: it publishes no tags, and `.zshrc` sets it to update itself.
- Writes a rollback script to `~/.mrk/defaults-rollback.sh`.

> **Note:** `scripts/defaults.sh` continues when a write fails. It counts the failed writes and reports the total at the end. The rollback script covers the writes that succeeded, and puts back each key's previous value exactly, with its type. Until 2026-09-11 it restored what `defaults read` prints instead, which turned lists, dictionaries, dates and data into text and garbled non-ASCII text.

**Options:**

```
make setup ARGS="--only dotfiles"      # Symlink the dotfiles only
make setup ARGS="--only tools"         # Symlink scripts/ and bin/ only
make setup ARGS="--only defaults"      # Apply the macOS defaults only
make setup ARGS="--only xcode"         # Install the Xcode Command Line Tools only
make setup ARGS="--only shell"         # Set the login shell and install oh-my-zsh only
make setup ARGS="--dry-run"            # Show the changes, but apply nothing
make setup-dry                         # Short form of --dry-run
make setup ARGS="--validate"           # Check the prerequisites first
make setup ARGS="--continue-on-error"  # Continue when a phase fails
make setup ARGS="--yes"                # Skip every confirmation prompt
make dotfiles                          # Short form of --only dotfiles
make tools                             # Short form of --only tools
make defaults                          # Short form of --only defaults
make trackpad                          # Apply the defaults and the trackpad settings
```

A dry run changes nothing. It creates no directory, writes no log, and runs no installer, `sudo` or `chsh`: it says what each step would do. Until 2026-09-27 it opened the Command Line Tools installer, accepted the Xcode licence with `sudo`, and could change your login shell.

## Phase 2 — Homebrew (`make brew`)

Script: `scripts/brew`

Phase 2 installs Homebrew and every package that the `Brewfile` lists.

Like Phase 1, it runs under the bash 3.2 that macOS ships. It has to: it is the phase that installs Homebrew, and with it Homebrew's bash. Until 2026-09-27 it required Homebrew's bash, so on a Mac without Homebrew it stopped with "bash 4+ required" before it could install anything. `make brew ARGS=--dry-run` works on such a Mac as well: it says that it would install Homebrew, and counts the Brewfile. A dry run needs no network either; until 2026-09-28 it stopped offline with "No internet connection".

**What it does:**

- Installs Homebrew when it is absent.
- Runs `brew bundle install` against the Brewfile.
- Asks you about each new package.
- Shows the mrk-picker TUI, so you can select the packages. If mrk-picker is absent, Phase 2 uses `gum`. The picker here has no `i ignore` key: Phase 2 keeps no ignore list, so a mark had nowhere to go and was dropped. `sync`'s picker keeps the key.
- With `--yes`, or with no terminal, Phase 2 asks nothing. It installs every package in the Brewfile, less what `--no-casks`, `--no-formulae` or `--only-formulae` leaves out. Until 2026-09-28 those flags were ignored there, and the whole Brewfile went to `brew bundle`.
- Stops before the picker when `brew list` fails, rather than showing every package as missing.

## Phase 3 — Post-Install (`make post-install`)

Script: `scripts/post-install`

Phase 3 configures the installed apps. Run Phase 2 first.

It can run in the same shell as Phase 2, whether that is `make all`'s or one opened before Homebrew was installed. When Homebrew is installed and not on the PATH, Phase 3 puts it there first, with `brew shellenv`. Until 2026-09-27 it logged topgrade, pyenv and pinentry-mac as not installed in that shell, and skipped their steps, on the Mac Phase 2 had just installed them on.

**What it does:**

- **Topgrade:** Symlinks `assets/topgrade.toml` to `~/.config/topgrade.toml`. A link already there is replaced, even one that points nowhere, and a real file is kept as `.bak`. Until 2026-09-27 a link that pointed nowhere failed Phase 3 on every run.
- **Links into `~` come only from `~/mrk`,** or from the checkout `MRK_ROOT` names, as in Phase 1. That covers the topgrade link and the three Claude Code links below. From any other checkout, Phase 3 skips the four with a warning, and runs the rest.
- **Browsers:** Applies the Safari defaults. The Safari defaults need Full Disk Access for your terminal, because Safari keeps its preferences in its sandbox container. Without it, Phase 3 skips them with one log line and still reports success. It installs no browser extensions; step 11 of "How to prepare for a new machine" says what carries them. It no longer installs Chrome and Brave managed policies: those were JSON files in `policies/managed/`, which is the Linux policy mechanism, and Chrome on macOS never read them.
- **App defaults:** Writes the settings for Audio Hijack, Fission, AlDente, and the Rogue Amoeba update options. They are written after the plist imports, so they land on top of your restored preferences. The Rogue Amoeba update options go only to the Rogue Amoeba apps that are installed.
- **Media Opener:** Builds `~/Applications/Media Opener.app` from `assets/media-opener/`. When you open an audio or video file, the app asks where to open it. Cancel is the default button, so a double-click by mistake opens nothing. For a file that Music can play, the other buttons are QuickTime Player and Music. For each other file, they are QuickTime Player and VLC. Phase 3 builds the app again only when its source changes. It deletes `~/Applications/Audio Opener.app`, the audio-only app that Media Opener replaces.
- **Default apps:** Runs `default-apps --apply`. It makes the app in `config/default-apps.tsv` the default for each file type and URL scheme in the list. The list gives Media Opener its audio and video types, and gives Big Louie Browser the web. macOS asks you to confirm each type in a dialog, so a run with `--yes` changes nothing. The build of its helper needs `swiftc`, from the Command Line Tools. See [How to keep the default apps current](#how-to-keep-the-default-apps-current).
- **The mrk remote:** When GitHub accepts your SSH key, Phase 3 changes the `origin` remote of `~/mrk` from HTTPS to SSH. A remote that uses SSH stays as it is.
- **Preferences pull:** Clones `mrk-prefs` when `~/.mrk/preferences/` is absent and GitHub accepts your SSH key.
- **Plist imports:** Imports the preference plists of the apps that `config/app-prefs.tsv` lists, which are the apps in the table below. `snapshot-prefs` reads the same file. Phase 3 skips an app that already has preferences — in `~/Library/Preferences`, or in its sandbox container for a sandboxed app such as Keka — so it never overwrites a live configuration. It also skips an app that is not installed yet. When Phase 3 then installs that app, as it does Big Louie Browser, it imports the plist immediately after. The imports run before any step that writes app defaults, the browser defaults included, because one key is enough to make an app look configured. Until 2026-09-27 they ran after, and the keys the Rogue Amoeba, Helium and Audio Hijack scripts wrote made six apps look configured: Loopback, SoundSource, Audio Hijack, Farrago, Piezo and Helium were never imported on the 2026-09-15 migration.
- **My own applications:** Imports every `io.github.sevmorris.*` plist that `snapshot-prefs` captured. This one does not check that the application is installed: several are tools with no bundle in `/Applications`, and on a new machine the preferences usually arrive before the application does, so an early import means the app finds its settings on first launch.
- **Dev runtimes:** Links Homebrew's openjdk into `/Library/Java/JavaVirtualMachines/`. Clones nvm into `~/.nvm` at a pinned commit, and refuses the release tag if the tag moved. It then installs the current Node LTS as nvm's default — only when nvm has no default yet, so an existing Node is never replaced. `.zshrc` then loads nvm in each shell without its own `nvm use`, and puts the newest installed Node that matches the default alias on the PATH itself. That takes about 30 ms, where `nvm use` took about 250; since 2026-09-28. Installs the Python that `.python-version` names with pyenv, only when no installed version matches it, and checks that it can run a subprocess. The pin is a prefix, `3.12`. When pyenv knows a newer patch, the run names it and does not build it: a new version starts without the pip packages of the old one.
- **My own applications, installed:** Installs Big Louie Browser, ClipHack, Dipstick, DoublEnder, Downlord, FilmStrip, KeyVault, Magic Backup Machine, Perfect Passwords Grabber, Transcoder and WaxOn/WaxOff from the most recent GitHub release of each, and only when the app in that release's DMG verifies, is signed by my Developer ID team, and is accepted by Gatekeeper as notarized; anything else is refused and counted as a failed step. Phase 3 skips an app that is already in `/Applications` — this bootstraps a Mac, it does not manage updates, and each of these apps checks GitHub for its own updates once it is running. To update one, use the app, or delete it and run `make apps`. The list is `config/companion-apps.txt`, one app on each line. `make apps` runs the same step on its own. Four apps are not in it, all retired: **Cypher/FL2601** (2026-09-23), which never came from here, since being sandboxed with no network entitlement it could not check for its own updates and was a Homebrew cask; **WireHack**, superseded by ClipHack; **Gearbox**, whose four panes are in Dipstick 0.4 and later; and **Barkeep** (2026-12-06), whose Brewfile window is the Homebrew window of Dipstick 0.17 and later. Phase 3 does not delete an installed copy of a retired app. Magic Backup Machine's repository is private, which is why the download prefers `gh` and its token; an unauthenticated request for a private release returns 404, indistinguishable from "no such release". Without `gh` logged in, Phase 3 now skips that app with a note — run `gh auth login`, then `make apps` — rather than counting a failed step. Until 2026-09-28 it counted, so on a new Mac `make all` stopped at Phase 3 and never built the TUI binaries.
- **Application Support restore:** Restores the Loopback configuration files. Phase 3 skips a file that exists.
- **Fonts:** Restores the fonts captured by `snapshot-prefs` into `~/Library/Fonts`. Phase 3 skips a font that is already installed.
- **GPG pinentry:** Points `gpg-agent` at `pinentry-mac`, so gpg asks for a passphrase in a window. Phase 3 adds one line to `~/.gnupg/gpg-agent.conf`, and it skips this step when the file already sets `pinentry-program`.
- **Config directory restore:** Restores the Calibre configuration into `~/Library/Preferences/calibre/`, when Calibre is installed. Phase 3 skips this step when `gui.json` exists. The Brewfile does not install Calibre: you install it and update it from its own download.
- **Claude Code guidance for `~/Projects`:** Links `assets/CLAUDE.md` to `~/Projects/CLAUDE.md` and `assets/projects-skills/` to `~/Projects/.claude/skills`. Neither lives inside a repository on its own, so both are tracked here and linked into place like a dotfile. A file already there and not a symlink is moved aside with a `.bak` suffix rather than overwritten.
- **Claude Code, every session — the skills:** Links each skill in `assets/projects-skills/` into `~/.claude/skills`, for example `~/.claude/skills/release-standards`. Claude Code reads `~/.claude/skills` in every session. It does not read `.claude/skills` in a parent folder, so the `~/Projects` link alone does not load the skills in a session that starts in a repository. Phase 3 removes a link in `~/.claude/skills` that points to a skill that is no longer in `assets/projects-skills/`. It also adds the SessionStart hook of the dependency-updates skill to `~/.claude/settings.json`. At the start of a session the hook reports any vendored binary (yt-dlp, FFmpeg, LAME, libopus) that is behind upstream and any open Dependabot alert, from a cache it refreshes in the background every 12 hours. The hook is added once; nothing else in `settings.json` is touched, and a file that is not valid JSON is reported as a failed step rather than rewritten.
- **Login items:** Phase 3 adds a login item for each app in [`config/login-items.txt`](../config/login-items.txt) that is installed. The file holds the path of each app, one on each line. `sync-login-items` keeps the file in step with System Settings.
- **Apps that must not start at login:** Phase 3 deletes the login items of Google Drive and NordVPN. `MRK_NOT_AT_LOGIN` in `scripts/lib.sh` names them. Each of these apps adds itself to the login items. NordVPN's installer starts the app in Phase 2, and the app adds itself. Google Drive adds itself each time it starts while its `AutoStartOnLogin` setting is on, which is its default. When Google Drive is installed, Phase 3 turns that setting off.
- **LaunchAgents:** Copies four LaunchAgents from `assets/launchagents/` to `~/Library/LaunchAgents/`, and loads them. Phase 3 skips an agent whose file did not change. `make uninstall` and `nuke-mrk` unload the four agents and delete them.
  - `com.user.clear_app_caches` runs `clear-app-caches` each day at 03:00, and when it loads.
  - `com.user.clear_derived_data` runs `clear-derived-data` each Sunday at 03:00.
  - `com.user.brew_update` runs `brew update` each day at 06:00, and when it loads. `make status` reads the result in its Upkeep panel.
  - `local.rx-update-check` runs `rx-update-check` each day at 11:00. Its log is `~/Library/Logs/rx-update-check.log`.

> **Note:** Phase 3 continues when a step fails. It counts the failed steps and reports the total at the end.

**Managed app preferences:**

The first column names the apps of `config/app-prefs.tsv`. `make check` fails when the two differ.

| App | Plist imported | Then written by mrk |
|---|---|---|
| iTerm2 | ✓ | — |
| Raycast | ✓ | — |
| Loopback | ✓ + App Support files | Auto-update off |
| Audio Hijack | ✓ | Theme, buffer size, external editor, external commands off, auto-update off |
| Farrago | ✓ | Auto-update off |
| Piezo | ✓ | Auto-update off |
| Typora | ✓ | — |
| Keka | ✓ | — |
| TimeMachineEditor | ✓ | — |
| MacWhisper | ✓ | — |
| Waves Central | ✓ | — |
| MusicBrainz Picard | ✓ | — |
| Big Louie Browser | ✓ (settings only) | — |

The third column is what the app-defaults scripts write into the same domain, after the import. Where a key is in both, mrk's value wins.

## Full Install

```bash
make all        # Runs setup + brew + post-install in sequence
exec zsh        # Reload shell after setup
```

To skip every confirmation prompt, pass `--yes` or set `NONINTERACTIVE=1`.

`make all` does not install the App Store apps. mrk does not install them at all; [docs/app-store-apps.md](app-store-apps.md) lists the ones that belong on this Mac. Install them from App Store.app, then run `make post-install` again — it restores preferences and login items only for apps that are installed.

---

# Day-to-Day Workflow

## How to keep the Brewfile current

Two tools manage the Brewfile: `sync` on the command line, and the Homebrew window of Dipstick.

**`sync`** reads the installed packages, compares them against the Brewfile, and adds the packages that are absent.

```bash
sync                  # Start the mrk-picker TUI, and select the packages
sync -n               # Show the additions, but change nothing
sync -c               # Commit the Brewfile and the description table after sync updates them
sync --push           # Commit them, and push the commit
sync -p               # Delete the entries for the packages you uninstalled
```

A program with no terminal, such as the Homebrew window of Dipstick, makes the same decisions with options, one package in each run. Each option takes only a package that `sync --check` shows, and refuses every other package:

```bash
sync --check --details                        # Show the candidates, with each cask's section and each description
sync --add NAME --section "Repo essentials"   # Add one formula to that section
sync --add NAME                               # Add one cask, filed by the category of its app
sync --ignore NAME                            # Add one name to ~/.mrk/sync-ignore
sync --prune NAME                             # Delete the entry of one package that you uninstalled
```

Each of these takes `-c` or `--push` too. With `--push`, the change goes to GitHub with no `mrk-push`. sync commits the Brewfile and the description table only, and no other file. It runs the secret scan first, and it pushes only when its commit is the one commit that GitHub does not have. Otherwise it keeps the commit, says why, and you push with `mrk-push`. The Homebrew window adds `--push` to its adds and prunes, as below.

A formula needs `--section`, because sync does not guess the section of a formula. [BIN-1 §2.8](https://sevmorris.github.io/mrk/bin/mrk-usage.html#sync) lists the options and what each one refuses.

**How sync works**

1. sync reads the Brewfile and builds the list of tracked packages.
2. sync runs `brew leaves --installed-on-request` and `brew list --cask` to read the installed packages. The `leaves` form returns the formulae that you asked for, and it drops the dependencies. When Homebrew gives a cask a new name, `brew list` shows the old name too, and sync ignores the old name.
3. sync compares the two lists and finds the packages that the Brewfile does not have.
4. sync drops the names that `~/.mrk/sync-ignore` lists, so those packages never reach the picker.
5. sync starts the **mrk-picker** TUI. Each candidate takes one of three answers:

| Key | Answer |
|---|---|
| `space` | Add the package to the Brewfile |
| `i` | Add the package to `~/.mrk/sync-ignore`, so sync stops offering it |
| neither | Decide later. sync offers the package again on the next run |

   Press `a` to select every package in the category, `enter` to confirm and `q` to quit. The header counts both answers.
6. sync offers to add the packages you declined to `~/.mrk/sync-ignore`.
7. sync reads each package you selected in Homebrew: its description, and for a cask, the app it installs.
8. sync asks you, through `gum`, which Brewfile section each formula belongs to. The question shows Homebrew's description of the formula.
9. sync files each cask by the category its app declares for itself, `LSApplicationCategoryType` in the app's `Info.plist`, under `## Casks - <Category>`: Audio, Communication, Developer Tools, Games, Productivity, Utilities, Video, and the other App Store categories. An app that declares no category goes to Utilities. A category with no section yet gets one, among the other cask sections in alphabetical order.
10. sync adds each entry to its section in alphabetical order.
11. sync writes each new package's description to `tools/picker/descriptions.tsv`, so `check-picker-desc` still passes.

The description is Homebrew's own. A cask whose name does not say what the product is gets the product's name in front: `github` is described as "GitHub Desktop — Desktop client for GitHub repositories". sync writes a description only for a package that has none, so you can reword one in `descriptions.tsv` and sync keeps your words. When Homebrew has no description, sync adds the package and names it, and you write the description yourself. With `-n`, sync shows each section and description, and writes nothing.

**The description table.** `tools/picker/descriptions.tsv` holds one line for each package: the name, a tab, and the description. The lines are in byte order of the name, and a line that starts with `#` is a comment. To write or change a description by hand, keep that shape. `check-picker-desc` refuses a line that has spaces in place of the tab. mrk-picker embeds the file when it is built, so run `make picker` to see a change in the picker.

sync never moves an entry that is already in the Brewfile. To refile an app, move its line to another `## Casks -` section by hand, and it stays there.

If `brew list` fails, sync stops. An empty package list would make `-p` mark every Brewfile entry for deletion.

When `-p` deletes a Brewfile entry, sync also deletes the package's description from `tools/picker/descriptions.tsv`, so `check-picker-desc` still passes. A formula and a cask with the same name share one description, and sync keeps it while either one is still in the Brewfile. With `-c`, sync commits both files together.

**The Homebrew window of Dipstick.** From Dipstick 0.17, the Homebrew window shows the Brewfile of `~/mrk` and uses sync to change it. To open it, click **Homebrew…** in the menu bar window, or press ⇧⌘B. Its Untracked list is the output of `sync --check --details`, so it drops the names in `~/.mrk/sync-ignore`. Add to Brewfile and Adopt run `sync --add`, Ignore runs `sync --ignore`, and Remove on a package that is not installed runs `sync --prune`. So the entry, its section and its description are the ones that sync writes. After each other edit to the Brewfile, the window runs `check-picker-desc --fix`. When **Commit and Push**, in the toolbar of the window, is on, the window adds `--push` to `sync --add` and `sync --prune`, and runs them in the console of Dipstick. So each add and each prune goes to GitHub as one commit, and you do not run `mrk-push` for it. The window does not commit its other edits. Commit those with `mrk-push` or `pushall`, which run the secret scan and the commit gates. Install, Upgrade, Uninstall and the other `brew` commands also run in the console.

The window replaced Barkeep, which is retired (2026-12-06). Barkeep 1.15.0 to 1.19.3 did the same in an mrk checkout. The Homebrew window shows only the Brewfile of `~/mrk`, and only on a Mac with Apple silicon. For another Brewfile, or on an Intel Mac, keep Barkeep 1.19.3.

**Hand edits.** An edit by hand writes no picker description, and neither did Barkeep 1.14.0 and earlier, which added and deleted Brewfile lines itself. `mrk-push` and `pushall` settle that before they commit: they run `check-picker-desc`, and when it fails they run `check-picker-desc --fix`, which writes Homebrew's description for each package that has none, in the words and places sync would use, and deletes each description no Brewfile entry uses. It never changes a description that is already there. This also catches an edit you committed with a plain `git commit`. When Homebrew has no description for a package, the commit goes ahead with a warning that names it, and you write that one yourself. To do it before you push, run:

```bash
check-picker-desc --fix
```

Until 2026-09-27 each Barkeep add failed CI until the package was described by hand.

> **Note:** The mrk-picker binary is at `bin/mrk-picker`. It is platform-specific, and gitignore excludes it. If the binary is absent, build it with `make picker`.

**The ignore list (`~/.mrk/sync-ignore`)** holds one formula name or cask name per line. Do not add a `brew` or `cask` prefix. A `#` character starts a comment.

sync drops these names on every run, so a package that you keep installed but do not want in the Brewfile stops appearing.

**How the file is created.** sync creates the file when you accept the offer described below. You can also write the file yourself. To start an empty one, run `touch ~/.mrk/sync-ignore`.

**The offer to ignore a declined package.** sync shows the new packages in the picker, and you select the ones to add. It then offers the packages you declined, and you select the ones to ignore. sync adds each name you select to `~/.mrk/sync-ignore`, and shows the name it added.

The offer changes only the ignore list. It does not change the Brewfile. If you decline the offer, sync writes nothing, and it offers the same packages again on the next run. With `--dry-run`, sync shows the names but writes no file.

sync only adds to the file. It keeps your comments, your blank lines and your order, and it adds each new name at the end.

> **Note:** `make sync` can add back a package that you deleted from the Brewfile on purpose, because the package is still installed. To stop this, accept the offer to ignore the package, add the name to `~/.mrk/sync-ignore` yourself, or uninstall the package.

## How to keep the app preferences current

Configure an app, and then run `snapshot-prefs`. This command exports the preferences and pushes them.

```bash
snapshot-prefs
```

**How snapshot-prefs works**

1. snapshot-prefs exports the preference plist for each app that `config/app-prefs.tsv` lists, with `defaults export`. It reads the copy the app uses: `~/Library/Preferences/<id>.plist` when that file exists, and the app's sandbox container otherwise. It skips an app with no preferences yet and keeps the copy it saved before. It also skips an app whose container macOS does not let it read, keeps the saved copy, and names the permission to give. It does not quit any app, because `defaults export` already sees an open app's changes. Of Big Louie Browser, it saves only the settings. It leaves out the names of sites, and it does not save bookmarks, passwords or history.
2. snapshot-prefs copies the config directories that are not defaults domains into `config/`. Calibre is one example: its settings and conversion presets live in `~/Library/Preferences/calibre/`. It does not copy the plugin code, which reinstalls from Calibre's plugin manager. It copies only `plugins/*.json` (the per-plugin settings) and `plugins/*/account` (the DeACSM Adobe activation, which cannot be recreated without a re-authorization).
3. snapshot-prefs keeps MusicBrainz Picard's settings in `config/picard/settings.ini`. Picard writes its OAuth tokens into the same file as its settings, `~/.config/MusicBrainz/Picard.ini`, so snapshot-prefs keeps the settings sections only and replaces each credential with `<redacted>`. The copy is history to compare, not a backup: post-install never restores it, and Magic Backup Machine keeps the real file.
4. snapshot-prefs converts each binary plist to xml1, and then scans every file for secrets.
5. snapshot-prefs leaves out a plist that changed only in keys the app rewrites on its own. Those keys are update-check times, window and menu bar positions, launch counters, and the versions that ran. It puts that plist back as the last commit has it, and names it. It commits a plist with any other change whole, those keys included.
6. snapshot-prefs commits the changes in `~/.mrk/preferences/` with a timestamped message, and lists each file it commits with the keys that changed.
7. snapshot-prefs pushes to `sevmorris/mrk-prefs` on GitHub.

You can run snapshot-prefs more than once. When nothing changed, or nothing but those keys, it reports "No changes to push." If the push of an earlier run failed, the next run pushes that commit, and the output ends with "Pushed to". "No changes to push." thus means that mrk-prefs has the last commit. To see what it would commit first, run `snapshot-prefs --dry-run`: it exports into a scratch copy, reports, and leaves `~/.mrk/preferences/` as it was.

`snapshot-prefs --check` shows the same commit as lines for a program to read. Each line has the file, the key and the change, separated by tabs. The change is `added`, `deleted` or `changed`, or `unread` for a file that the run cannot read. It also changes nothing. It shows no line for a commit that an earlier run did not push. `make status` shows that commit under Unrecorded.

To keep the preferences of one more app:

1. Find the bundle id of the app: `plutil -extract CFBundleIdentifier raw "/Applications/Name.app/Contents/Info.plist"`.
2. Add a line for the app to `config/app-prefs.tsv`. Put the bundle id, the plist name, the full path of the app and its name on the line, separated by tabs. Keep the lines in byte order.
3. Add the app to the table in "Managed app preferences" in this manual.
4. Run `snapshot-prefs --dry-run`. Make sure that the app's plist shows as new.
5. Run `snapshot-prefs`.

> **Caution:** `config/calibre/plugins/DeACSM/account/` holds real key material. It is kept deliberately — it cannot be
> regenerated without a re-authorization — and the secret scanner does not flag it, because its XML element names match none
> of the scanner's patterns. Nothing else will warn you it is there. This is why `sevmorris/mrk-prefs` must stay private.

> **Caution:** snapshot-prefs scans every staged file for API keys and tokens before it commits. If the scan finds a match, snapshot-prefs stops and asks you to confirm. It does not ask when `NONINTERACTIVE=1` is set or when there is no terminal — in those two cases it aborts. Read the reported lines before you answer. `mrk-push` applies the same gate to the mrk repository, and `pushall` applies it to every repository it commits. snapshot-prefs also refuses to start while a merge or rebase in `~/.mrk/preferences` is unfinished, and it checks before it exports anything.

## How to pull the app preferences

```bash
pull-prefs
```

`pull-prefs` clones `mrk-prefs` into `~/.mrk/preferences/`. If the clone exists, `pull-prefs` fast-forwards it instead.

`pull-prefs` only fetches the data. `post-install` does the restore. It imports each defaults-domain plist with `defaults import`, restores the Application Support files, and copies the config directories back into `~/Library/Preferences/`.

`post-install` skips an app that it finds already configured, so it does not overwrite your live settings. For a defaults domain, it skips when the domain holds any settings — in `~/Library/Preferences`, or in the app's sandbox container, where a sandboxed app such as Keka keeps them. It restores the preferences of an app, and registers its login item, only if the app is installed when it runs, so run it again after you install the App Store apps. For a config directory such as Calibre, it skips when `gui.json` exists, and it also skips when the directory holds any other file. To restore into a directory that already has files, delete the directory first. Quit an app before you restore it.

> **Note:** `make post-install` runs `pull-prefs` for you when `~/.mrk/preferences/` is absent and GitHub accepts your SSH key.

## How to configure the Dock

> **Caution:** `dock-setup` deletes every item from the Dock before it adds the new items, and it does not ask you to confirm. It does save the layout first: it exports `com.apple.dock` to `~/.mrk/plist-backups/com.apple.dock.plist` and appends a `defaults import` line to `~/.mrk/defaults-rollback.sh`. The snapshot is written once and never refreshed, so a second `make dock` cannot overwrite the original with the layout it just applied.

**`dock-setup`** fills the Dock from the list in `config/dock.txt`. The list is the Dock of this Mac. Its last item is the `~/Work Apps` directory, which dock-setup adds only when it exists.

```bash
make dock                 # Replace the Dock with the list
make dock ARGS=-n         # Show the Dock it would make, but change nothing
```

To change the items or their order, edit `config/dock.txt`:

1. Put one item on each line, from left to right. Finder is always first, and needs no line.
2. Write the full path of the item. For an item in your home directory, you can start the path with `~/`.
3. A path that ends in `.app` is an app. Any other path is a directory. dock-setup adds a directory next to the Trash, as a stack that shows a list sorted by name.
4. A line that starts with `#` is a comment.

dock-setup reads the whole list before it changes the Dock. If the file is absent, has no app, or has a line that is not a path, dock-setup stops, and the Dock does not change. dock-setup needs `dockutil`, and it installs dockutil when dockutil is absent.

Before you run `make dock`, run `dock-setup --check` to compare the list with the Dock. It shows each item of the list as `docked` or `undocked`, or `unknown` when it cannot read the Dock. It also shows each app or directory in the Dock that the list does not have, as `unlisted`. `make dock` deletes these items, so add each one that you want to keep to the list. `--check` changes nothing.

## How to keep a macOS setting

A setting you change in System Settings is the one change that no mrk command records. To keep it, add its key to `config/defaults.tsv`. **`defaults-watch`** finds the key.

```bash
defaults-watch            # Snapshot, wait for Return, snapshot again, compare
```

1. Run `defaults-watch`, and wait for it to ask.
2. Change the one setting in System Settings, and then press Return.
3. defaults-watch shows each key that changed, with its old value and its new one. For a key that `config/defaults.tsv` already sets, it says whether the new value is the one mrk sets. For any other key, it shows the line to add to the file.
4. Add that line to `config/defaults.tsv`, with a tab between the fields.
5. Add a line for the key to `docs/defaults/descriptions.tsv`, at the place of the key in `config/defaults.tsv`. `make check` fails until the line is there.
6. Run `mrk-defaults --check` to compare the file with this Mac. A line that ends in `set` shows a key that has the value mrk sets.

Each line of `config/defaults.tsv` has six fields, separated by tabs. They are the domain, the key, the type, the value, when mrk writes the key, and the section of the [defaults reference](https://sevmorris.github.io/mrk/defaults/). The comments at the top of the file give the details. Each line of `docs/defaults/descriptions.tsv` has nine fields, separated by tabs. They are the domain, the key, a title, a category, the macOS default, the preference, the description, the reason and a note. The comments at the top of that file give the details too.

defaults-watch changes nothing. It lists window positions, timestamps and counters apart, as probably not the setting. `config/defaults.tsv` cannot hold a key for this Mac alone (`-currentHost`), a key for all users, or a dictionary. For those, defaults-watch says what to use instead.

To stop mrk from writing a key, skip the key:

```bash
mrk-defaults --skip DOMAIN KEY --revert DOMAIN KEY     # Turn a key off
mrk-defaults --unskip DOMAIN KEY --key DOMAIN KEY      # Turn it on again
```

`--skip` adds the key to `config/defaults-skip.tsv`, and `make defaults` then does not write it. `--revert` puts back the value that the key had before mrk wrote it. `--unskip` and `--key` do the opposite. The key stays in `config/defaults.tsv` and in the defaults reference. In the mrk Settings window of Dipstick, the switch of a key does the same. Commit the list with `mrk-push` or `pushall`, so that it moves to your next Mac.

## How to keep the login items current

**`sync-login-items`** compares the system login items against `config/login-items.txt`, and then updates the repository.

```bash
sync-login-items          # Select the items to add or delete
sync-login-items -n       # Show the changes, but write nothing
sync-login-items -c       # Commit the changes after the update
```

**How sync-login-items works**

1. sync-login-items reads the system login items with AppleScript.
2. sync-login-items reads the tracked apps in `config/login-items.txt`.
3. sync-login-items drops the new items that `~/.mrk/login-items-ignore` lists. It also drops Google Drive and NordVPN.
4. sync-login-items shows the differences in both directions.
5. sync-login-items starts a `gum` selector, so you can choose the items.
6. sync-login-items offers to add the new items you declined to `~/.mrk/login-items-ignore`.
7. sync-login-items updates `config/login-items.txt`.

> **Caution:** If System Events returns no login items, or if the AppleScript fails, sync-login-items stops and shows an error. It does not continue, because an empty list looks the same as a complete list of deletions, and sync-login-items would then offer to delete every tracked item. Give Automation access in System Settings → Privacy & Security → Automation, and then run the command again.

**The apps that must not start at login** are Google Drive and NordVPN. `MRK_NOT_AT_LOGIN` in `scripts/lib.sh` names them. Each one adds itself to the login items again: NordVPN after each upgrade, and Google Drive each time it starts, unless its `AutoStartOnLogin` setting is off. `make update`, `update-full` and Phase 3 delete their login items, and show each one they delete. `make update ARGS=--formulae` upgrades no app, so it does not. sync-login-items never offers them.

**The ignore list (`~/.mrk/login-items-ignore`)** holds one login-item name per line. Use the app name, and do not add the `.app` suffix. A `#` character starts a comment.

sync-login-items drops these names on every run. An app that you keep as a login item, but do not want in `config/login-items.txt`, stops appearing.

**How the file is created.** sync-login-items creates the file when you accept the offer described below. You can also write the file yourself. To start an empty one, run `touch ~/.mrk/login-items-ignore`.

**The offer to ignore a declined item.** sync-login-items shows the new items, and you select the ones to add. It then offers the items you declined, and you select the ones to ignore. sync-login-items adds each name you select to `~/.mrk/login-items-ignore`, and shows the name it added.

The offer changes only the ignore list. It does not add, delete or track anything in `config/login-items.txt`. If you decline the offer, sync-login-items writes nothing, and it offers the same items again on the next run. With `--dry-run`, sync-login-items shows the names but writes no file.

sync-login-items only adds to the file. It keeps your comments, your blank lines and your order, and it adds each new name at the end.

> **Note:** Some apps add themselves back to the login items after an update. sync-login-items then offers the app again. A later sync can track it again. To stop this, accept the offer to ignore the app, or add the name to `~/.mrk/login-items-ignore` yourself.

> **Note:** sync-login-items drops the ignored names from the new items only. A name in the ignore list does not delete an item that `config/login-items.txt` already tracks. If an app is both tracked and in the ignore list, `post-install` still adds the app at install time. sync-login-items shows these apps under "Ignored, but still tracked", and it offers to delete them from `config/login-items.txt`.

**The list file (`config/login-items.txt`)** holds the full path of each tracked app, one on each line. The path ends in `.app`. A line that starts with `#` is a comment. The paths are in byte order, so sync-login-items adds a new path before the first path that sorts after it. You can edit the file yourself. `make check` fails when a line is not the path of an app, when the paths are not in byte order, or when the file lists an app two times.

**A program can make the same decisions.** `sync-login-items --check` shows what a run would offer, one line for each item, with no prompt. It writes nothing. `--add`, `--ignore` and `--remove` each make one decision for one item, with no prompt. Each decision refuses an item that `--check` does not show. [BIN-1](bin/mrk-usage.html#sync-login-items) gives the details.

## How to keep the default apps current

**`default-apps`** compares the app that opens each file type and URL scheme with the list in `config/default-apps.tsv`.

```bash
default-apps                 # Show each type, the listed app and the app that opens it now
default-apps --apply         # Set each type that another app opens, or no app opens
default-apps --snapshot      # Record in the list each type that you gave to an app by hand
default-apps --snapshot -n   # Show the changes, but write nothing
```

An app can make itself the default for a type when you install it. For example, MusicBrainz Picard took `.mp4` files, and Fission took `.webm` files. `default-apps` shows such a type as `differs`, and `--apply` gives it back to the listed app.

> **Note:** macOS asks you to confirm each change in a dialog. `--apply` changes one type at a time and waits two minutes for each answer. Read the buttons before you click: their order is not always the same. A type that you keep for the other app is not a failure, and `--apply` asks about it again on the next run.

**To give a type to a different app**, use Finder: select a file of that type, use Get Info, set Open with to the app, and click Change All. Then run `default-apps --snapshot` to record the choice in the list, and commit the list. `--snapshot` records only the choices that you make by hand. It does not record an app that made itself the default.

**The list file (`config/default-apps.tsv`)** holds one type on each line: the type, a tab, and the bundle identifier of the app. A type is a uniform type identifier, such as `public.mp3`, or `scheme:NAME` for a URL scheme, such as `scheme:https`. To find the type of a file, run `mdls -name kMDItemContentType FILE`. A line that starts with `#` is a comment. [BIN-1](bin/mrk-usage.html#default-apps) gives the details.

## How to check the day's work and the installation

**`mrk-status`** is a TUI dashboard. It shows what this Mac holds that is not recorded yet, what is behind, Time Machine, and then the installation. The `status` command runs the same binary.

```bash
mrk-status                # Start the TUI dashboard
status                    # The same binary
make status               # The same panels, shown as text
```

The panels are in the left pane, and their lines are in the right pane, each with its fix beside it. Press `f` to run the selected panel's first fix. Press `r` to run all the checks again. [What `make status` checks](#what-make-status-checks) lists the panels.

Dipstick shows the same panels in the menu bar. See [Companion apps](#companion-apps).

## mrk-menu

**`mrk-menu`** starts any mrk task. It groups the commands into categories: Daily, Brewfile, Login items, Preferences, Diagnostics, Maintenance, Setup, Migration, and Nuclear options. Daily comes first, with the three commands that record a change: `sync --push`, `sync-login-items -c` and `mrk-push`. Maintenance has `tidy-projects`, for its report, and `tidy-projects --apply ff,refs,worktrees,branches`. Setup and Migration, which a Mac runs once, come last. It runs each command in the same terminal. `mrk-menu --json` shows the same list as JSON, for Dipstick's Commands pane; BIN-1 gives its keys.

```bash
mrk-menu
```

**Layout**

mrk-menu first shows a splash screen with the version and the short git SHA. Press any key to continue. mrk-menu then shows two panes: the categories on the left, and the items on the right. The footer shows the command for the selected item, such as `$ make defaults`. It also shows the result of the last run, either `✓ ok` or `✗ exited N`.

**Key bindings**

| Key | Action |
|---|---|
| `j` `k` / `↑` `↓` | Move the cursor |
| `enter` / `→` / `l` | Open the category, then start the item |
| `esc` / `←` / `h` | Go back |
| `1`–`9` | Go to that entry in the active pane |
| `/` | Start filter mode, and search every item in every category |
| `?` | Show or hide the help panel |
| `q` / `ctrl-c` | Quit |

**Filter mode**

Press `/` anywhere in the menu. Type any part of an item name, a description or a category. mrk-menu shows each match as `Category › item`, and it updates the list as you type. Press `↑` or `↓` to move, `enter` to start the item, and `esc` to cancel.

**Nuclear options**

The `nuke-mrk` entry is under Nuclear options. To confirm it, type the word `nuke`. Press `esc` to cancel.

## Companion apps

Two native macOS apps come with mrk. Each app has its own repository, and the links below go to them. `make post-install` installs the two from their releases, with the other apps that `config/companion-apps.txt` lists. Barkeep, which managed the Brewfile in a window, is retired: use the Homebrew window of Dipstick.

**[KeyVault](https://github.com/sevmorris/KeyVault)** manages your SSH keys, your GPG keys, your API keys, your secure notes and your stored files. KeyVault does not hold all five the same way, and the difference decides how each one moves to a new machine.

- **API keys and notes.** KeyVault owns these. It keeps each one in the login Keychain, and nothing else holds a copy.
- **Stored files.** KeyVault owns these too. It keeps each one encrypted in the directory `~/Library/Application Support/KeyVault/Files`, not in the Keychain. It stores files only after you set a master passphrase. If you delete the original, nothing else holds a copy.
- **SSH and GPG keys.** KeyVault reads the key material in `~/.ssh` and `~/.gnupg`. It shows the keys and it generates new ones, but it never copies the private keys into the Keychain.

A KeyVault backup goes out as one passphrase-encrypted OpenPGP archive. Any `gpg` reads that archive, so the backup does not need KeyVault.

> **Caution:** The KeyVault archive holds the API keys, the notes and the stored files only. It does not hold your SSH keys, and it does not hold your GPG keys. Use `make snapshot-keys` for those. See "How to prepare for a new machine".

> **Caution:** `snapshot-prefs` does not export the KeyVault preferences, and it must not: they are a manifest of what the vault holds. From 2026-09-02 until 2026-09-30 it did, because the export of every `io.github.sevmorris.*` domain took KeyVault's with the rest. It now leaves KeyVault out, and deletes a saved copy that it finds. Use the KeyVault export for the API keys, the notes and the stored files. Use `make snapshot-keys` for the key files.

**[Dipstick](https://github.com/sevmorris/Dipstick)** shows the `mrk-status` dashboard in the menu bar. It runs `mrk-status --json` and shows the same four panels. Its icon shows the worst result. Dipstick does no checks of its own, so the menu bar and the dashboard agree, with one exception. mrk-status checks the login items only from a terminal, because System Events would ask Dipstick for Automation access.

Each fix is a button. Most buttons show their command, and run it in `~/mrk`, as the `f` key does in `mrk-status`. Six fixes have a pane in mrk Settings, the second window of Dipstick: `make snapshot-prefs`, `make sync-login-items ARGS=-c`, `make defaults`, `make trackpad`, `make dock` and `scripts/default-apps --apply`. Their buttons show the name of the pane, and open it. The pane shows the changes first, and runs nothing until you click one of its buttons.

**Settings…** in the menu bar window opens mrk Settings. Each of the first five panes runs the check mode of one mrk script and shows the result.

- **App Preferences** shows the changes that `snapshot-prefs --check` finds. Its **Snapshot…** button runs `make snapshot-prefs`.
- **macOS Defaults** shows each key that `defaults.sh --check` compares with this Mac, with the description of the key. The switch of a key turns it off with `mrk-defaults --skip` and `--revert`, and on with `--unskip` and `--key`.
- **Login Items** compares `config/login-items.txt` with the login items of this Mac. Its buttons run `sync-login-items --add`, `--ignore` and `--remove`.
- **Dock** changes `config/dock.txt`, the list that `make dock` uses. `dock-setup --check` checks each item.
- **Default Apps** shows the app that opens each type in `config/default-apps.tsv`, from `default-apps --check`. A type that another app opens shows that app. Its **Snapshot…** button runs `default-apps --snapshot`. Its **Apply…** button runs `default-apps --apply` in the console, where macOS asks about each type. Dipstick 0.15 has this pane.
- **Commands** lists the commands of `mrk-menu`, in the same groups, from `mrk-menu --json`. Its **Run** button runs a command exactly as the pane shows it, after it asks. For `nuke-mrk`, you must type `nuke` first. Every command runs in the console. The list marks some commands `terminal`, such as `sync`, which can show a picker. The console can show a full screen, so it runs them too. This pane does not open another pane or the Homebrew window in place of a command, as the fixes do. Dipstick 0.9 has this pane.

Dipstick reads `scripts/mrk-contract` before it gives an mrk script an option. It lists, as JSON, the options that each script of the checkout takes, and the words of its `--check` lines. It also lists the Make targets that need a terminal. When a script does not take an option, the app runs nothing and says that this mrk is older than the app. Then run `make pull`. When a script takes the option and refuses the command line, the app shows the reason that the script gives.

The panes do not commit. Use `mrk-push` or `pushall` to commit their changes. After a change, Dipstick runs `mrk-status` again, and the Unrecorded panel shows the fix.

Dipstick runs every command in its console, a window of its own. These are the fixes of the menu bar, and `make snapshot-prefs`, `make defaults`, `make trackpad`, `make dock` and `default-apps --apply` from the panes, one at a time. The console is a terminal of Dipstick's own, so you see each prompt and type your answer there. Press ⌃C or ⌘. to stop the command. When the command stops, Dipstick checks the pane again and runs `mrk-status` again. Dipstick does not quit while a command runs in the console.

The console can show a full screen. So `make sync ARGS=--push` and `make brew` show their lists to select from in the console, and the mrk-menu button shows mrk-menu there. Nothing opens Terminal. Dipstick 0.10 and later do this. The fix for a package the Brewfile does not have opens the Untracked list of the Homebrew window, which adds, adopts or ignores each package with `sync`. Dipstick 0.17 and later do this. Dipstick 0.7 to 0.16 opened Barkeep 1.17.0 or later instead, when one was installed.

While mrk Settings or the console is open, Dipstick shows a Dock icon and a menu bar. When both close, only the menu bar icon stays.

macOS checks the permissions of Dipstick, not of Terminal, for the commands that Dipstick runs. The Login Items pane and `make update` use System Events, so macOS asks once whether Dipstick can control System Events. If you decline, the Login Items pane tells you where to give the permission. If `make update` cannot upgrade a cask, give Dipstick the App Management permission in System Settings → Privacy & Security. Dipstick can also need permission to get the data of another app, for example when `make defaults` cannot write a key in a protected domain. Give it that permission there too.

Without Full Disk Access, Dipstick cannot read the key of Mail, or the settings of Time Machine. Without permission to get the data of other apps, it cannot read the keys of TextEdit and Passwords either. `mrk-defaults --check` shows such a key as `noaccess`, and `make defaults` passes over it.

Phase 3 installs Dipstick, and `config/login-items.txt` lists it, so Phase 3 adds Dipstick to the login items too.

## Standalone Utilities

These tools are in `~/bin/`, symlinked from `mrk/bin/`. They have no Make target, so run them directly.

| Command | Purpose |
|---|---|
| `clear-app-caches` | Clears the cache directories of Slack and Chrome — every Chrome profile. It never touches profile data, and it leaves Chrome's GPU caches alone |
| `clear-derived-data` | Clears the Xcode DerivedData directory |
| `photon-reset` | Prepares the models of iZotope Photon again after a macOS update, when Photon opens a file but does not process it. Quit Photon first |
| `rx-update-check` | Sends a notification when a newer version of iZotope RX is on iZotope's downloads page. It downloads no installer. Use `rx-update-check --status` to see the versions and send no notification |
| `mrk-push` | Commits and pushes `~/mrk`, then deletes the old GitHub Pages deployments. Scans every file the commit carries for secrets first, from whichever directory you run it in. Refuses to run while a merge or rebase in `~/mrk` is unfinished. When `check-picker-desc` fails, runs it with `--fix` first, so a package added by hand goes in with its description |
| `prune-deployments` | Deletes the old GitHub Pages deployments and keeps the ten newest. It finds the repository from the origin remote, or use `--repo OWNER/NAME`. Outside a git repository, such as in `~`, it works on every Pages site you own. It always protects the deployment that serves the site, so a failed deploy cannot cause it to delete the live one. Use `--dry-run` first |
| `pushall` | Commits and pushes each repository in `~/Projects`, and then commits and pushes `~/mrk`. Scans the staged files for secrets before each commit. It stages only the tracked files. It leaves a repository alone, and reports it as failed, while a merge, rebase or cherry-pick in it is unfinished. When `check-picker-desc` fails in mrk, runs it with `--fix` before it commits mrk. Use `pushall --dry-run` to run the scan and change nothing |
| `tidy-projects` | Finds the clutter in the git repositories under `~/Projects` and in `~/mrk`: merged branches, finished worktrees, stale remote-tracking refs, GitHub Pages deployments and build output. With `--apply` it deletes only the items that it can prove are safe. On a terminal, the report then asks which cleanups to make: `a` for every cleanup, `s` for every cleanup but `deploys`, or Return for none. With `--check` it shows the cleanups as lines for the Upkeep panel of `mrk-status`. The `projects-maintenance` Claude Code skill runs it |
| `update-full` | Full update pass. It pulls mrk, and relinks any scripts and dotfiles the pull changed. It quits the applications, and installs the macOS updates for the installed version and the package updates. It deletes the login items of Google Drive and NordVPN, which a cask upgrade can add again. It builds the Go tools again, runs `clean-ds` and `brew doctor`, and then offers a reboot. It never installs a major macOS upgrade. It stops with an error when there is no terminal, unless you give `--yes`. The `update --full` command is the same command |
| `clean-ds` | Removes the `.DS_Store` files from the local disk. It does not examine `~/Library`, `~/Desktop`, the network volumes, or the external volumes. Use `clean-ds --dry-run` to see the files first |
| `nuke-mrk` | Moves `~/mrk` and `~/.mrk` to the Trash, deletes the `~/bin` symlinks, the dotfile symlinks, the `~/Projects/CLAUDE.md` link, the Claude Code skill links and the SessionStart hook post-install added to `~/.claude/settings.json`. It unloads the four LaunchAgents and deletes them, and offers the rollbacks. It does NOT change Homebrew. `mrk-menu` lists it under Nuclear options |

> **Caution:** `update-full` quits every running application and can restart the Mac. It does not install a major macOS upgrade, such as macOS 27 to macOS 28 — its macOS step is `macos-updates`, the same command as `make updates`, which names each major upgrade and leaves it alone. Until 2026-09-16 that step ran `softwareupdate -ia`, which installs every update Apple lists, and on macOS 26.7 it started a download of macOS 27. Install a major upgrade from System Settings › General › Software Update, when you choose to. To stop `softwareupdate` does not stop a download it started; cancel it in the same place.

> **Caution:** `tidy-projects --apply deploys` deletes GitHub Pages deployments, and a deleted deployment cannot come back. Run `tidy-projects` without `--apply` first, and read the report. On a terminal, the report then asks which cleanups to make, and `a` includes `deploys`. To keep the deployments, answer `s` or press Return.

> `nuke-mrk` deletes more than `make uninstall`. Use `make uninstall` to unlink mrk only. Use `nuke-mrk` to get a clean machine for a test installation.
>
> **Caution:** before it deletes anything, `nuke-mrk` lists any uncommitted change, unpushed commit or stash in `~/mrk` or `~/.mrk/preferences` and stops unless you answer `y`. The fresh clone it tells you to make cannot contain them. Until 2026-09-11 it trashed them without a word — including the Brewfile commit its own pre-nuke `sync -c` had just made, because `sync -c` commits and does not push. That commit is now pushed when it is the only one waiting. If you decline to run the rollback scripts, `nuke-mrk` keeps them in `~/.mrk`: the defaults, hardening and services ones, with `~/.mrk/plist-backups/`. The settings they undo are still in force, and a reinstall adds to them rather than recording mrk's own values as the originals. Until 2026-09-11 they went to the Trash with the rest, and until 2026-09-27 the services one still did. If you accept, `nuke-mrk` names the apps whose preferences the defaults rollback would delete whole, and asks about those separately.

## How to update the manual

This file is the manual. Edit it, and then push it.

```bash
$EDITOR ~/mrk/docs/manual.md
cd ~/mrk
git add docs/manual.md
git commit -m "docs: update manual"
git push
```

GitHub renders this file in the repository, so the [link in the README](../README.md) always shows the current text.

---

# How to prepare for a new machine

Do these eleven steps on the **old machine** before you transfer. They run in the same order as the migration checklist in SMAC-1, and the first one is first for a reason: it is the only step with no second chance.

**1. Bundle your SSH and GPG keys**

> **Caution:** `snapshot-prefs` carries no private key, and it must not. `mrk-prefs` is a git repository. Keys go into their own encrypted archive instead.

```bash
make snapshot-keys
```

`snapshot-keys` bundles `~/.ssh`, `~/.gnupg`, your code-signing identities and the two credentials DoublEnder's Cloud edition keeps out of git — its GCS service-account key and `ingest.env` — into one passphrase-encrypted OpenPGP archive. It writes the archive to `~/Desktop` and pushes it nowhere. Use `ARGS="-o PATH"` to write it somewhere else, and `ARGS=-n` to see what it would bundle first.

> **Caution:** The identities need two passphrases. macOS asks for a `.p12` passphrase of its own, on top of the archive passphrase. Store both in your password manager. Apple reissues a lost certificate, but the private key is generated once — no archive, no key, no signing.

`snapshot-keys` does not carry notarytool credentials, because a keychain profile has no export. Note which profile names your release scripts use — grep for `--keychain-profile`, and check every script, not only `release.sh` — and recreate each one with `xcrun notarytool store-credentials` on the new machine.

The script refuses to write inside `~/mrk` or `~/.mrk`, because `nuke-mrk` deletes both. Copy the archive to an encrypted external disk, and keep the passphrase in your password manager.

**2. Export the KeyVault vault and the browser passwords**

`snapshot-keys` covers the key files. It does not cover the secrets KeyVault owns.

Start KeyVault, and export the vault. KeyVault writes its own passphrase-encrypted OpenPGP archive, which holds the API keys, the notes and the stored files. Put that archive on the transfer disk too.

> **Note:** The two archives hold different things, and you need both. `snapshot-keys` holds the files in `~/.ssh` and `~/.gnupg`, the signing identities and DoublEnder's Cloud credentials. The KeyVault export holds the API keys and the notes from the login Keychain, and the files that KeyVault stores. Neither one holds the other's contents.

> **Caution:** Export the passwords of Big Louie Browser before you erase this Mac. The browser encrypts them with keys in the login Keychain of this Mac. mrk and Magic Backup Machine do not copy those keys, so a new Mac cannot open the saved passwords.

1. In Big Louie Browser, select **File → Export → Passwords…**, and save the file on the encrypted transfer disk. The file is plain text. Do not save it in a folder that a cloud service or a backup copies.
2. Select **File → Export → Bookmarks…**, and save that file on the same disk.
3. Write down the saved cards, identities and notes. The export does not hold them. Keep them in your password manager.

On the new machine, select **File → Import Bookmarks and Passwords…** in the browser. Then delete the password file.

**3. Sync the Brewfile**

```bash
make sync ARGS=--push
```

This command adds the packages that you installed since the last sync. It then commits the Brewfile and the description table, and pushes the commit. If sync keeps the commit, it says why: run `mrk-push`.

**4. Snapshot app preferences**

```bash
make snapshot-prefs
```

This command exports the preference plists of the apps that `config/app-prefs.tsv` lists, the Application Support files, the config directories, your installed fonts and a manifest of your git repositories. It then pushes them. Check that the push succeeded: the output ends with "Pushed to git@github.com:sevmorris/mrk-prefs.git". If nothing changed since the last snapshot, the output ends with "No changes to push." instead, and mrk-prefs is current. Any other last line is a failure: correct the cause, then run the command again.

**5. Capture the login items**

```bash
make sync-login-items ARGS=-c
```

Login items live in the system's LaunchServices database, and `config/login-items.txt` knows only the ones captured the last time this ran. Anything added since exists on this machine and nowhere else, and Phase 3 on the new machine would restore the stale list.

**6. Capture the default apps**

```bash
default-apps --snapshot
```

`config/default-apps.tsv` knows only the choices captured the last time this ran. This command records each type that you gave to an app by hand since then. Phase 3 on the new machine sets the types in the list. Step 7 pushes the change.

**7. Push any pending mrk changes**

```bash
cd ~/mrk
git status
git push
```

**8. Push the project repositories**

```bash
pushall
```

`restore-repos` brings `~/Projects` back to the new machine from GitHub: it clones what the manifest records, and nothing more. Since 2026-09-27 Magic Backup Machine also backs up `~/Projects`, so what is not on GitHub comes back from its copy instead, but only as it was at the last backup. That is why step 9 comes after this one. `pushall` commits and pushes the branch each repository is on, including a repository kept one folder down, such as `FloppyLetters/FloppyLetter2601`, and then names what it leaves behind — commits on other branches that are on no remote, stashes, and folders in `~/Projects` that are not repositories. Deal with each one: push the branch, and apply or drop the stash. A folder that is not a repository comes back only from the Magic Backup Machine copy.

Files a repository ignores are not pushed either; Magic Backup Machine's copy carries them. That copy is not encrypted. DoublEnder's Cloud credentials travel encrypted in the `snapshot-keys` archive instead (step 1), so exclude them from Magic Backup Machine's `~/Projects` source and no plain copy reaches the backup disk.

`pushall` does not push DoublEnder's Cloud overlay, `~/Projects/DoublEnder-cloud.git`: its files are versioned beside the public repository, which ignores them. `pushall` names the overlay's unpushed commits and uncommitted changes with the rest of what it leaves behind. Commit and push them with `decloud commit` and `decloud push`.

**9. Run a Magic Backup Machine backup**

Open Magic Backup Machine and run a full backup to the local and external destinations. It copies the Logic Pro projects, the audio presets, the browser profiles in its sources and the other data that mrk does not manage, and `~/Projects`. Run it after step 8: its copy of `~/Projects` is the only one of what `pushall` leaves off GitHub.

**10. Verify SSH authentication**

```bash
ssh -T git@github.com
# Expected: Hi sevmorris! You've successfully authenticated...
```

The new machine needs your SSH key. `make post-install` uses it to pull mrk-prefs.

**11. Note anything not covered by mrk**

Write down the apps, the license keys and the settings that mrk does not manage:

- The App Store apps. mrk does not install them, and they are not in the Brewfile; [docs/app-store-apps.md](app-store-apps.md) is the list. On the new machine, sign in to App Store.app and install them by hand. Then run `make post-install` again: it restores preferences and login items only for apps that are installed, and Chrono Plus, which is a login item, comes from the App Store.
- Calibre. It is not in the Brewfile, because it updates from its own download. On the new machine, download it from calibre-ebook.com and install it. Then run `make post-install` again: Phase 3 restores the Calibre settings only when Calibre is installed.
- The software licenses. Export them from your license manager.
- The system settings that `defaults write` does not cover.
- The VPN configurations and the certificates.
- The browser extensions. Safari's extensions come from the App Store, and Chrome and Brave can carry theirs with their own sync. Add the extensions of Big Louie Browser again by hand.

---

# How to set up a new machine

## Prerequisites

- macOS. mrk is developed and tested on macOS 27, on Apple silicon. It can work on macOS 13 to macOS 26.
- An internet connection.
- Your GitHub SSH key. You can also create a key and add it later.

Nothing needs installing first. Phases 1 and 2 run under the bash that macOS ships, and Phase 2 installs Homebrew. Until 2026-09-27 both needed Homebrew's bash, so neither could run on a Mac without Homebrew.

## Step 1 — Clone mrk

**If SSH already works:**

```bash
git clone git@github.com:sevmorris/mrk.git ~/mrk
```

**If SSH does not work yet**, clone over HTTPS:

```bash
git clone https://github.com/sevmorris/mrk.git ~/mrk
```

Then create your SSH key and add it to GitHub. Phase 3 needs the key to pull mrk-prefs. When GitHub accepts the key, Phase 3 changes the remote of `~/mrk` to SSH.

## Step 2 — Phase 1: the shell and the dotfiles

```bash
cd ~/mrk && make setup && exec zsh
```

This step configures the shell, symlinks the dotfiles, and applies the macOS system preferences.

Phase 1 skips two keys until their apps have preferences: one for Mail and one for TextEdit. Both apps keep their preferences in a container, which the app makes when you set it up or first use it. After you set up Mail and use TextEdit, run `make defaults` again.

## Step 3 — Add your SSH key to GitHub, if you need to

If you cloned over HTTPS, add your SSH key now. Do this before Phase 3.

```bash
# Generate a new key
ssh-keygen -t ed25519 -C "your-email@example.com"

# Copy the public key
cat ~/.ssh/id_ed25519.pub | pbcopy

# Add to GitHub: github.com → Settings → SSH and GPG keys → New SSH key
# Then verify:
ssh -T git@github.com
```

## Step 4 — Phase 2: Homebrew

```bash
make brew
```

This step installs Homebrew and every formula and cask in the Brewfile. It is the slowest step, and its duration depends on the number of packages.

It does not install App Store apps. mrk tracked them as Brewfile `mas` entries until 2026-09-11, and nothing could install one: `mas install` needs root, and `brew bundle` never runs as root. [docs/app-store-apps.md](app-store-apps.md) lists the apps instead. Install them from App Store.app before Step 5.

`post-install` restores the preferences and login item of an app only if the app is installed. Chrono Plus is a login item and an App Store app. If you install it later, run `make post-install` again.

## Step 5 — Phase 3: the app configuration

First log `gh` in. Phase 2 installed it, and Phase 3 needs it for Magic Backup Machine, whose repository is private:

```bash
gh auth login
```

Without it, Phase 3 skips Magic Backup Machine and says so; run `make apps` once `gh` is logged in.

Then give your terminal Full Disk Access: System Settings › Privacy & Security › Full Disk Access. Phase 3 needs it for the Safari settings. Without it, Phase 3 skips them and still reports success — on 2026-09-15 that is what happened on this Mac. If you grant the access later, run `make post-install` again.

```bash
make post-install
```

This step configures the apps, imports your preferences, and adds the login items. If GitHub accepts your SSH key, this step also pulls your preferences from `mrk-prefs`.

If `~/.mrk/preferences/` is empty, your SSH key was not ready. Run these two commands:

```bash
make pull-prefs
make post-install   # Run it again to import the plists
```

## Step 6 — Restore your secrets

Phase 3 installs KeyVault. Your secrets are not on the new machine yet, because `mrk-prefs` carries none of them. You made two archives on the old machine, and each one restores by its own route. Skip either one that you do not use.

**SSH and GPG keys**

```bash
make restore-keys ARGS=~/Desktop/mrk-keys-<timestamp>.asc
```

`restore-keys` decrypts the archive, puts `~/.ssh` and `~/.gnupg` back, corrects the permissions that SSH and GPG demand, and imports your code-signing identities into the login Keychain. macOS asks for the `.p12` passphrase during the import — that is the second passphrase, not the archive one. To see the contents first, add `-l`:

```bash
make restore-keys ARGS="-l ~/Desktop/mrk-keys-<timestamp>.asc"
```

`restore-keys` never overwrites in place. It moves an existing `~/.ssh` or `~/.gnupg` aside with a timestamp first, and it puts them back if the restore fails.

`restore-keys` leaves DoublEnder's Cloud credentials in the archive for now, and says so. They belong inside `~/Projects/DoublEnder`, which is not cloned yet, and writing them there first would stop `restore-repos` from cloning it. They go back after the repositories, below.

**API keys, notes and stored files**

> **Caution:** Set a master passphrase in KeyVault before you import an archive that holds stored files. Without one, KeyVault stops the import and writes nothing.

1. Copy the KeyVault archive from the transfer disk.
2. Start KeyVault.
3. Set a master passphrase in **Settings**.
4. Import the archive, and give it the archive passphrase.

KeyVault writes the API keys and the notes back into the login Keychain. It writes the stored files back into its own directory. KeyVault reads `~/.ssh` and `~/.gnupg` directly, so your SSH and GPG keys show in KeyVault as soon as `restore-keys` puts the files in place.

Check the result:

```bash
ssh -T git@github.com                      # GitHub authentication
gpg --list-secret-keys                     # GPG secret keys
security find-identity -v -p codesigning   # signing identities
```

**Your repositories**

`snapshot-prefs` recorded which repositories this machine had, and `pull-prefs` brought that manifest down in Phase 3. Clone them all back:

```bash
make restore-repos          # ARGS=-n to see what it would clone first
```

`restore-repos` skips any repository already on disk. It lists bare repositories but never clones one: a bare overlay shares its working tree with another repository, so a plain clone puts the files in the wrong shape. Set those up by hand.

Then put back the credentials that live inside the projects:

```bash
make restore-keys ARGS="--projects ~/Desktop/mrk-keys-<timestamp>.asc"
```

`--projects` restores only those, and only into a project that is cloned. It asks for the archive passphrase again, because this is a new run.

## Step 7 — Check the installation

```bash
make status     # Check the installation, and what is unrecorded
make doctor     # Check that ~/bin is on the PATH
```

Read the output. Correct every item that has a ✗ mark or a ⚠ mark.

## How to install with one command

```bash
cd ~/mrk
make all
exec zsh
gh auth login   # Magic Backup Machine's repository is private
make apps       # installs it, now that gh can reach it
```

`make all` cannot pause for `gh auth login`, so it skips Magic Backup Machine and says so; the last two commands install it. Then install the App Store apps in [docs/app-store-apps.md](app-store-apps.md) from App Store.app, and run `make post-install` again to restore the preferences and login items it skipped for them.

---

# Command Reference

## Commands you can run from anywhere (`~/Makefile`)

`make setup` symlinks `~/Makefile` from `dotfiles/`. Every target of `~/mrk/Makefile` works from `~/` through it, `ARGS` included. The ones below work by name. Any other, such as `make update` or `make status`, works through a rule that hands it to `~/mrk`. Until 2026-09-30 only the ones below did. Run `make help` from `~/` to see both lists.

**Brewfile**

| Command | Description |
|---|---|
| `make sync` | Sync the installed packages into the Brewfile (`-c` commit · `--push` commit and push · `-n` dry run · `-p` prune) |

**Preferences**

| Command | Description |
|---|---|
| `make snapshot-prefs` | Export the app preferences, and push them to mrk-prefs (`ARGS=-n` dry run) |
| `make pull-prefs` | Clone or pull the app preferences from mrk-prefs |

> `snapshot-prefs` writes to the private mrk-prefs repository, and it pushes. `pull-prefs` and `post-install` use that data to restore your preferences on a new machine. A separate `snapshot` command, which exported plists into the public repository where nothing read them, was retired on 2026-09-28.

**Keys**

| Command | Description |
|---|---|
| `make snapshot-keys` | Bundle `~/.ssh`, `~/.gnupg`, the code-signing identities and DoublEnder's Cloud credentials into a passphrase-encrypted OpenPGP archive (`ARGS="-o PATH"` · `ARGS=-n` dry run · `ARGS=-f` overwrite · `ARGS=--no-signing` skip the identities) |
| `make restore-keys ARGS=<archive>` | Restore `~/.ssh`, `~/.gnupg`, the identities and the project credentials from that archive (`ARGS="-l <archive>"` lists the contents · `ARGS="--projects <archive>"` only the project credentials, after `restore-repos`) |
| `make restore-repos` | Clone the repositories listed in the mrk-prefs manifest (`ARGS=-n` dry run) |

> No preferences command touches a private key.
>
> `snapshot-prefs` pushes to a git repository, so a private key must never reach it. `snapshot-keys` writes one encrypted file to a path you choose, and it pushes nowhere. The two share no destination, on purpose.
>
> `snapshot-keys` refuses to write inside `~/mrk` or `~/.mrk`. `nuke-mrk` moves both directories to the Trash, and an archive that a wipe deletes is not a backup. (`make uninstall` deletes neither.)
>
> The archive is ordinary OpenPGP. `gpg -d <archive> | tar -tvf -` reads it on any machine, with no mrk installed.
>
> **The signing identity has two passphrases.** The archive has one. The `.p12` inside it has a second, which macOS asks for in its own dialog. Store both. A good archive with a forgotten `.p12` passphrase does not give the identity back.
>
> `snapshot-keys` does not carry notarytool credentials, and cannot. A keychain profile has no export, and no tool but notarytool can read one — `security` cannot even confirm that a working profile exists. Recreate each profile your release scripts name with `xcrun notarytool store-credentials`, and check one with `xcrun notarytool history --keychain-profile <name>`.
>
> **An Apple ID password reset revokes every app-specific password**, so it silently invalidates every notarytool profile you own. The profiles still exist; they just return HTTP 401. Recreate each one after a reset.

**Build Tools**

| Command | Description |
|---|---|
| `make picker` | Build the mrk-picker TUI binary |
| `make mrk-status` | Build the mrk-status TUI binary |
| `make mrk-menu` | Build the mrk-menu TUI binary |
| `make build-tools` | Build the three TUI binaries — mrk-picker, mrk-status and mrk-menu. They are linked into `~/bin` only when you build in `~/mrk` (or `$MRK_ROOT`). It finds Homebrew's Go when Homebrew is not on the PATH, as in `make all` on a new Mac |

**General**

| Command | Description |
|---|---|
| `make help` | Show the commands in `~/` and in `mrk/` |

## Commands from `~/mrk/`

**Bootstrap**

| Command | Description |
|---|---|
| `make all` | Run the full installation: setup, brew, post-install and the TUI binaries |
| `make setup` / `make install` | Phase 1: the shell, the dotfiles and the macOS defaults |
| `make setup-dry` | Show the Phase 1 changes, but apply nothing |
| `make brew` | Phase 2: the Homebrew formulae and casks |
| `make post-install` | Phase 3: the app configuration and the login items |

To skip the confirmation prompts, pass `ARGS=--yes`.

**Partial Phases**

| Command | Description |
|---|---|
| `make dotfiles` | Symlink the dotfiles only |
| `make apps` | Install my own applications from their GitHub releases only, skipping any already in `/Applications` |
| `make tools` | Symlink `scripts/` and `bin/` into `~/bin` only |
| `make defaults` | Apply the macOS defaults only |
| `make trackpad` | Apply the macOS defaults and the trackpad settings |
| `make harden` | Apply the optional macOS security settings |
| `make trim-services` | Turn off the background services that this Mac does not need. `ARGS=-n` shows the services, and changes nothing. `~/.mrk/services-rollback.sh` turns them on again |
| `make dock` | Replace the Dock contents with the items in `config/dock.txt`. `ARGS=-n` shows the Dock it would make, and changes nothing |

**Maintenance**

| Command | Description |
|---|---|
| `make sync` | Sync the installed packages into the Brewfile |
| `make sync-login-items` | Sync the system login items into `config/login-items.txt` |
| `make update` | Upgrade every package, with topgrade or with brew upgrade. topgrade runs every step even when one fails. After topgrade, it deletes the login items of Google Drive and NordVPN, which a cask upgrade can add again. The run ends by saying which failed and that the others ran. `ARGS=--formulae` upgrades only the Homebrew formulae, and `ARGS=--casks` only the casks, with brew and without topgrade. The `update` shell function takes `--formulae` and `--casks` too |
| `make updates` | Install the macOS updates for the installed version, with `macos-updates`. It never installs a major upgrade: it names each one and leaves it alone. `ARGS=-n` lists the updates and installs nothing |
| `make uninstall` | Delete the `~/bin` symlinks, unload the four LaunchAgents and delete them, and offer the rollbacks |
| `make maintain` | Run the periodic housekeeping (see `maintain` in BIN-1) |
| `make pull` | Fast-forward the mrk repository to origin, then rebuild and relink what the pulled commits changed. That is the Go tools when `tools/` changed, the `~/bin` links when `scripts/` or `bin/` did, and the dotfile links when `dotfiles/` did. A pull that changed none of these does nothing more. `PULL_BUILD=0` skips the rebuild. The check-updates prompt at shell start and `update-full` both pull this way |
| `make check` | Run every gate in `scripts/ci-check`: the picker and defaults descriptions, a secret scan over every tracked file, the commit gates, each test in `tests/`, shellcheck over every tracked bash script, and gofmt, go vet and go test. BIN-1 §2.21 names each test and what it guards |
| `make ci` | Run the local validation, and build the TUI binaries |
| `make tidy` | Run `go mod tidy` in every Go tool directory |

**Diagnostics & Launchers**

| Command | Description |
|---|---|
| `mrk-menu` | Start the TUI launcher (see [mrk-menu](#mrk-menu) above for the keys) |
| `make status` | Show the dashboard's panels as text: `mrk-status --plain`. The `status` command opens the same panels in the mrk-status dashboard |
| `make doctor` | Check that `~/bin` is on the PATH. `make doctor ARGS=--fix` adds it to `.zshrc` |
| `make fix-exec` | Set the executable bit on the scripts and the `~/bin` symlinks, and remove a `~/bin` symlink whose script is gone from the repository |

---

# What `make status` checks

`make status` shows four panels as text. The `status` command shows the same panels in the mrk-status dashboard, where **f** runs a panel's fix. Both are one program: until 2026-09-30 `make status` ran a separate bash copy of the checks, and the two kept drifting apart. The daily panels come first:

- **Unrecorded** — What the next Mac would not get. Homebrew packages that are installed but not in the Brewfile, and Brewfile entries that are not installed, as `sync` itself counts them. The login items that `config/login-items.txt` does not track, the tracked apps that are not login items, and the tracked apps that the ignore list names, as `sync-login-items` counts them. mrk-status checks the login items only from a terminal. Uncommitted changes and unpushed commits in `~/mrk` and in each repository in `~/Projects`. The repositories that the manifest does not record, and those with no origin remote. The app preference changes that the next `snapshot-prefs` would commit. They are information until the last snapshot is more than 7 days old, and then they are a warning. An app whose preferences `snapshot-prefs` cannot read is a warning too. The commits in `~/.mrk/preferences` that mrk-prefs does not have, which the next `snapshot-prefs` pushes.
- **Upkeep** — `~/mrk` behind `origin/main`, as of the last fetch. The Go tools that are older than their source. The outdated Homebrew packages, with the casks that update themselves, as of the last `brew update`: the formulae on one line, with `make update ARGS=--formulae`, and the casks on another, with `make update ARGS=--casks`. A cask upgrade replaces an app, which can be open, so you can upgrade the formulae first and the casks later. An app that already updated itself to the latest version is not counted. A LaunchAgent runs `brew update` every morning, and the panel warns when its last check is 2 days old or more. The macOS updates for the installed version; a major upgrade is named, and never counted. Safari and the Command Line Tools count as updates, whatever their version. nvm, Node and the pyenv Python, when a newer release is out: `make update` does not upgrade them, so a line under each warning gives the command. `mrk-status` asks for the newest nvm and Node at most once a day. The cleanups of `tidy-projects` that lose no work, in the repositories under `~/Projects` and in `~/mrk`: merged branches, finished worktrees, stale remote-tracking refs and default branches behind origin. The fix is `bin/tidy-projects --apply ff,refs,worktrees,branches`. A line under it counts the GitHub Pages sites past 10 deployments and the build directories. That line has no fix, because their cleanups delete what cannot come back. The survey asks GitHub and takes about 7 seconds, so `mrk-status` runs it at most every two hours, and shows its age. `mrk-status` does not count an item that is gone since the survey.
- **Time Machine Backups** — Whether Time Machine has a destination, and how old the last backup is. The panel warns after a day, and shows an error after seven. Without Full Disk Access, the app that runs status, such as Dipstick, cannot read the settings of Time Machine. Then the line says so, and has no fix.
- **Installation** — The installation checks, as one panel:
  - **Dotfiles** — The files that mrk symlinked into `~/`, and the files that are absent.
  - **Tools** — The `~/bin` symlinks that work, and the symlinks that are broken.
  - **Shell** — Your login shell. It must be zsh.
  - **PATH** — Whether `~/bin` is on the PATH.
  - **Homebrew** — The installed version.
  - **Brewfile** — How many formulae and casks it tracks. What is installed against it is under Unrecorded.
  - **macOS Defaults** — How many keys of `config/defaults.tsv` have the value that mrk sets, as `mrk-defaults --check` counts them, and each key that differs or is absent. A key that waits for its app's preferences is counted as waiting. It includes the trackpad keys only when you applied them with `make trackpad`. A key in `config/defaults-skip.tsv` is not in the count, and the line says how many keys are skipped. A key that the app that runs status cannot read without Full Disk Access is named on a line of its own.
  - **Default Apps** — How many types of `config/default-apps.tsv` open in the listed app, as `default-apps --check` counts them. The line names each type that another app opens, with that app, and each type that no app opens. Its fix is `scripts/default-apps --apply`. If you gave the type to the other app on purpose, run `default-apps --snapshot` instead. A type whose app is not installed is not in the count.
  - **Security Hardening** — Whether mrk applied the hardening.
  - **Displaced files** — Shown *only when backups exist*: how many, and the most recent. This is a report, not a health check, so with nothing to report it is left out. See [What the backups are](#what-the-backups-are).

Each line carries its fix where it has one. Examples are `make sync ARGS=--push` for a package the Brewfile lacks, and `bin/pushall` for a project with commits not pushed.

---

# State Files

mrk writes its state to `~/.mrk/`. gitignore excludes this directory.

| File / Directory | Purpose |
|---|---|
| `~/.mrk/preferences/` | The clone of `sevmorris/mrk-prefs`. Holds the app plists, the Application Support files and the config directories |
| `~/.mrk/backups/` | The timestamped backups of the dotfiles that setup replaced |
| `~/.mrk/install.log` | The log of the three phases. When the log is larger than 10 MB, the next run moves it aside and starts a new log |
| `~/.mrk/plist-backups/` | Copies of the preference domains that post-install and `dock-setup` change, saved before the change. `~/.mrk/defaults-rollback.sh` imports them again |
| `~/Projects/CLAUDE.md` | Symlink to `assets/CLAUDE.md`. Guidance Claude Code reads for the whole `~/Projects` tree; linked by `make post-install` |
| `~/.claude/skills/<skill>` | One symlink for each skill in `assets/projects-skills/`, for example `release-standards`. These links load the skills in every session, also in a session that starts in a repository under `~/Projects`. After you add a skill, run `make post-install` again. post-install also adds the SessionStart hook of dependency-updates to `~/.claude/settings.json`. Its cache and acknowledgements live in `~/Library/Caches/dependency-updates`, which nothing needs to carry to a new Mac |
| `~/Projects/.claude/skills` | Symlink to `assets/projects-skills/`. Claude Code loads the skills from it only in a session that starts in `~/Projects`. The script paths in the skills and in `~/Projects/CLAUDE.md` go through it. Linked by `make post-install`. The whole directory is linked, so a skill added there needs no change to post-install |
| `~/.mrk/defaults-rollback.sh` | Undoes the macOS system defaults that `make defaults` wrote, and the app plists that post-install imported. For each import it holds a line that deletes the app's whole preferences domain, and run long after the import, that line takes every setting made in the app since. `make uninstall` and `nuke-mrk` therefore name those apps and ask about them separately. Until 2026-09-27 they ran the whole file on one yes: on this Mac, 33 apps' preferences. It does **not** cover the app-preference scripts that Phase 3 runs for Safari, AlDente, Audio Hijack, Fission and Rogue Amoeba. Nor does it cover the default apps that `default-apps --apply` sets. Those scripts write their defaults directly |
| `~/.mrk/hardening-rollback.sh` | Undoes the security hardening |
| `~/.mrk/services-rollback.sh` | Undoes `trim-services`: turns the background services it disabled back on. `make uninstall` and `nuke-mrk` offer it, and `nuke-mrk` keeps it when you decline. Until 2026-09-27 neither offered it, and `nuke-mrk` sent it to the Trash while the services stayed off |
| `~/.mrk/sync-ignore` | The formula names and cask names that `sync` does not offer. One name per line. sync creates this file when you accept its offer to ignore a declined package |
| `~/.mrk/login-items-ignore` | The login-item names that `sync-login-items` does not offer. One name per line. sync-login-items creates this file when you accept its offer to ignore a declined item |

### What the backups are

When `make setup` links a dotfile into `~`, it checks the destination first. If
a file is already there and it is **not** a symlink — a `.zshrc` you wrote
before mrk existed — setup **moves** it into `~/.mrk/backups/<timestamp>/`
rather than deleting it. If the destination is already the correct symlink,
setup skips the file and no backup is made.

So the directory holds the machine's *pre-mrk* dotfiles. The repository is the
source of truth for mrk's dotfiles; the backup is the one copy of what those
files replaced, which the repository never had.

Before 2026-09-27 a backup could hold more than that. Setup linked every entry
in `dotfiles/`, so a `dotfiles/.claude/` folder moved the real `~/.claude` into
the backup and left `~/.claude` pointing into the repository. Setup now links
files only. If `~/.claude` is a symlink on a Mac set up before then, the real
one is in `~/.mrk/backups/`.

Two consequences:

1. **On a clean install the directory does not exist at all.** It is created
   only at the moment setup actually displaces a file, so its absence means
   setup never found one. That is not a fault, and running `make install`
   again will not create it: setup skips destinations that are already correct
   symlinks.

2. **Nothing restores them.** No script reads a backup back into place —
   `make uninstall` does not, and neither does anything else. They are an inert
   archive you would copy from by hand. `nuke-mrk` moves the whole `~/.mrk`
   directory to the Trash, backups included.

Once a new machine is working, the backups have served their purpose. Keep them
only if you still want the option of reading what a dotfile looked like before
mrk replaced it.


To undo the macOS defaults that mrk applied, and nothing else, run this command:

```bash
grep -vE '^defaults delete [^ ]+ >/dev/null 2>&1 \|\| true$' ~/.mrk/defaults-rollback.sh | bash
```

> **Caution:** `bash ~/.mrk/defaults-rollback.sh` runs the whole file. That also deletes the whole preferences of every app whose settings post-install imported, with every setting made in them since. `make uninstall` asks about that part separately, and names the apps.

---

# Troubleshooting

| Problem | Solution |
|---|---|
| `make setup` fails at the Xcode Command Line Tools | 1. Run `xcode-select --install`. 2. Wait for the installation dialog to close. 3. Run `make setup` again |
| Setup shows "Created N backup(s)" | A file was in the place of a dotfile link. Setup moved the file into the backup directory, and linked the dotfile. 1. Open the file in `~/.mrk/backups/`. 2. Copy the settings that you need into the dotfile in `~/mrk/dotfiles/`. See [What the backups are](#what-the-backups-are) |
| post-install skips the plist imports | GitHub does not accept your SSH key. 1. Add the key to GitHub. 2. Run `make pull-prefs`. 3. Run `make post-install` again |
| mrk-picker does not appear | Build the binary again with `make picker` |
| `~/bin` is not on the PATH | If `~/.zshrc` already adds it, as mrk's does, the shell has not read it: open a new terminal, or run `exec zsh`. Otherwise run `make doctor ARGS=--fix`, which adds `~/bin` to the PATH in `.zshrc`. mrk-status says which case it is |
| `make status` shows "packages in the Brewfile are not installed" | You removed the package, or Phase 2 did not install it yet. If you removed it, run `make sync ARGS=-p`. If it is not installed yet, run `make brew`. The package name can differ from the formula name: check it with `brew info <pkg>` |
| `make sync` shows "Brewfile is up to date. No new packages found." | The Brewfile already has every installed package. Do nothing |
| `make snapshot-prefs` skips an app | The app is not installed, `defaults export` failed, or macOS does not let snapshot-prefs read the app's preferences. snapshot-prefs lists the skipped apps when it exits. For the last cause, it keeps the saved copy and names the permission. Give the app that runs snapshot-prefs the permission to get the data of other apps, in System Settings → Privacy & Security. Then run it again |
| post-install reports that a login item exists | Ignore this message. `add_login_item` checks before it adds an item |
| `sync-login-items` stops with "System Events returned no login items" | macOS denied Automation access, or System Events did not answer. 1. Open System Settings → Privacy & Security → Automation. 2. Give your terminal access to System Events. 3. Run the command again |
| `make defaults` reports "N default(s) failed to apply" | A managed or locked key rejected the write. The other defaults did apply, and the rollback script covers them. `make defaults` then exits 1, and Phase 1 counts it as a warning. Read the log for the key names |
