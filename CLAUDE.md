# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

Personal macOS dotfiles repo (zsh, vim, nvim/LazyVim, git, Karabiner). This is the **canonical source of truth** for the user's configs. The installer **symlinks** these files into `$HOME`, so editing a file here is live immediately — no copying, no drift. Edit configs here, not in `$HOME`.

There is no build or test suite. `install.sh` applies everything; `shellcheck` (CI) is the only lint.

## Install / apply changes

```bash
bash install.sh          # idempotent; re-run anytime
```

`install.sh` is the heart of the repo and the only executable, run under `set -euo pipefail`. It is **idempotent** — every step guards against re-running. When adding a config, follow the existing pattern: add a `link "<repo-file>" "<dest>"` call. The `link()` helper backs up any existing real file to `*.backup` once, then symlinks; re-running is a no-op when the link is already correct.

What it does, in order: bootstraps Homebrew → `brew bundle` from `Brewfile` (installs and upgrades only what it declares) → copies fonts → installs Oh My Zsh (`KEEP_ZSHRC=yes`) + the `you-should-use` and `fzf-tab` plugins → updates git submodules → **symlinks** `.zshrc`, `.p10k.zsh`, `.vimrc`, `.vim`, `nvim`, `karabiner.json`, `ghostty/config`, `ghostty/shaders`, `agterm/ghostty.conf`, `agterm/keymap.conf`, `ccstatusline/settings.json`, `bin/ascii-cols`, `bin/ask-codex`, `services/*.workflow` into place → copies `launchd/*.plist` into `~/Library/LaunchAgents/` and reloads the ones that changed → `npm install -g ccstatusline` → imports Vorssaint settings (first run only) → registers `.gitconfig` via `git config --global --add include.path` → applies `defaults write` macOS tweaks.

When run via `curl` (no `.vimrc` in cwd), it first clones the repo with `--recurse-submodules` and re-execs itself. `REPO_DIR` is resolved as the script's own dir so symlinks point at absolute repo paths.

## Architecture notes

- **Two editors, two plugin models — do not mix them:**
  - **vim** (`.vimrc` + `.vim/`): plugins are **git submodules** under `.vim/bundle/`, loaded by **Pathogen**. Add via `git submodule add <url> .vim/bundle/<name>`. Don't hand-edit `bundle/` contents — upstream checkouts. Kept as a lightweight fallback for machines that only have `vim`.
  - **nvim** (`nvim/` → `~/.config/nvim`): **LazyVim** starter. Plugins are managed by `lazy.nvim`, **not** submodules — pinned in `nvim/lazy-lock.json` (commit it for reproducibility). Never add nvim plugins as submodules. Primary editor (`EDITOR=nvim`).
- **`.zshrc`** is repo-owned and symlinked. Oh My Zsh + Powerlevel10k (the theme comes from Homebrew, not OMZ themes). Brew-prefix-dependent `source` lines probe `/opt/homebrew` then `/usr/local` so the file is portable across Apple Silicon / Intel / Rosetta. The p10k prompt config (`.p10k.zsh` → `~/.p10k.zsh`) is also repo-owned and symlinked, so the prompt is reproducible on a fresh machine.
- **`.gitconfig`** is a *fragment* pulled in via `include.path` in `~/.gitconfig` — this keeps the user's `user.name`/`email` out of the repo while versioning shared settings.
- **`karabiner.json`** — full Karabiner profile. Rules: Caps Lock → Hyper (⌘⌃⌥⇧), Hyper `+a/+s/+d` → input source Russian / English / toggle Serbian Cyrillic↔Latin, right cmd → backspace.
- **`ghostty/`** (→ `~/.config/ghostty/`): `ghostty/config` is the terminal config (symlinked to `~/.config/ghostty/config`). `ghostty/shaders` is a **git submodule** ([sahaj-b/ghostty-cursor-shaders](https://github.com/sahaj-b/ghostty-cursor-shaders)) symlinked to `~/.config/ghostty/shaders` — don't hand-edit it, it's an upstream checkout.
- **`agterm/`** (→ `~/.config/agterm/`): agterm, a libghostty-based terminal, does not read `ghostty/config` (its "Use my global Ghostty config" toggle is off on purpose: it would drag in Ghostty.app's tab binds). `agterm/ghostty.conf` repeats the terminal part of `ghostty/config` (shader, padding, the `ctrl+key_*` layout binds), so a change to one goes to the other; theme and font live in agterm's Settings, which win over the file. `agterm/keymap.conf` holds agterm's own shortcuts. Apply with `agtermctl config reload` / `agtermctl keymap reload`.
- **`bin/`** (→ `~/.local/bin/`): personal CLI helpers, one symlink per file. `ascii-cols` aligns tab-separated columns of pseudographics (boxes, arrows) so vertical lines never drift. `ask-codex` hands a public web-research question to Codex CLI and checks the cited sources locally. Never put a wrapper with a baked-in secret here (e.g. `psql-ro`) — this repo is public on GitHub.
- **`ccstatusline/settings.json`** (→ `~/.config/ccstatusline/`) — Claude Code status line config. The tool itself is npm-only (`npm install -g` in `install.sh`), not in the `Brewfile`. A `custom-command` widget that calls git runs it with `--no-optional-locks`: the status line polls every few seconds, and a plain `git status` takes `.git/index.lock` while refreshing the index, failing a concurrent commit/checkout/stash with «Another git process seems to be running». The built-in git widgets already set `GIT_OPTIONAL_LOCKS=0`.
- **`vorssaint/com.vorssaint.utils.plist`** — Vorssaint (menu bar toolkit) keeps its settings in UserDefaults, so this is a **snapshot, not a link**: refresh it with `defaults export com.vorssaint.utils vorssaint/com.vorssaint.utils.plist`. `install.sh` imports it only when the machine has no Vorssaint prefs yet, so an existing setup is never overwritten.
- **`services/`** (→ `~/Library/Services/`): Finder Quick Actions (Automator workflows), one symlink per bundle; macOS registers a symlinked bundle like a real one. `Open Claude Code in agterm` creates a session in the selected folder with `agtermctl session new` and types `claude` into its shell; `New agterm Session Here` is `open -a agterm <folder>`, since agterm ships no Finder services of its own. Automator's `PATH` lacks Homebrew, so `agtermctl` is called by absolute path. Both accept a file too and use its folder. Their `Info.plist` carries no `NSIconName`, so the items stay out of the Quick Actions submenu; re-saving a bundle in Automator may add it back. The script lives in `Contents/document.wflow` → `COMMAND_STRING`; a change to `Contents/Info.plist` (menu name, input type) needs `/System/Library/CoreServices/pbs -flush` to show up.
- **`launchd/`** (→ `~/Library/LaunchAgents/`): LaunchAgents, **copied, not linked**, and reloaded by `install.sh` when the repo copy differs; after editing one, re-run `install.sh`. `local.kotlin-lsp-unquarantine` clears the quarantine flag Homebrew puts on the `kotlin-lsp` cask: JetBrains signs it but leaves `bin/intellij-server`, `bin/lsp-router` and `libfilewatcher_jni.dylib` unnotarized, so without it Gatekeeper asks to approve each of them after every upgrade. It fires on a change in `/opt/homebrew/Caskroom/kotlin-lsp`, waits for brew to exit and does nothing on a machine without the cask. `local.kotlin-lsp-upgrade` runs `brew upgrade --cask kotlin-lsp` hourly, because kotlin-lsp builds are EAP and expire; it skips the run while a kotlin-lsp server is up (the upgrade deletes the old version's directory) and logs only an upgrade or an error, to `~/Library/Logs/kotlin-lsp-upgrade.log`.
- **Fonts** — `MesloLGS NF` (`fonts/*.ttf`), required by Powerlevel10k; **copied** into `~/Library/Fonts/` (not symlinked).

## Gotchas

- Scope a linter or formatter to the languages it understands, and run it locally before the push. `shellcheck` knows sh/bash/ksh, not zsh: exclude `.zshrc`, `.zprofile`, `*.zsh` (a shebang or a `shell=` directive does not help).
- The README raw-install URL and `REPO_URL` in `install.sh` both hardcode `Applemoon/configs` — keep in sync if the remote changes.
- After importing a fresh LazyVim config, commit `nvim/lazy-lock.json`; it's generated by `:Lazy sync`, don't fabricate it by hand.
- `.gitignore` ignores `.vim/.netrwhist`; `nvim/.gitignore` (from the LazyVim starter) ignores its own runtime junk.
- `ghostty/shaders` is a submodule, so a fresh clone needs `--recurse-submodules` (or `git submodule update --init`) before the shaders resolve; `install.sh` handles this in its submodule step.
- **ghostty config lives in exactly one place: `ghostty/config` (XDG).** Ghostty on macOS *merges* `~/.config/ghostty/config` **and** `~/Library/Application Support/com.mitchellh.ghostty/config[.ghostty]`, loading the App Support file **last so it overrides XDG**. The GUI "Open Config" button (`ghostty +edit-config`) opens whichever exists and is non-empty, preferring App Support — so if an App Support config exists, GUI edits land there and silently override the repo. Keep the App Support file **absent/empty** so both loading and the GUI resolve to the XDG symlink. Ghostty also accepts the `config.ghostty` filename (with extension) in either location. Use `~/…` (not hardcoded `/Users/<name>/…`) for paths like `custom-shader` — Ghostty expands `~`, and the repo must stay portable across machines/usernames.
