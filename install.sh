#!/bin/bash
set -euo pipefail

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[1;33m'; NC='\033[0m'
info()  { echo -e "${GREEN}[INFO]${NC} $1"; }
warn()  { echo -e "${YELLOW}[WARN]${NC} $1"; }
error() { echo -e "${RED}[ERROR]${NC} $1"; exit 1; }

# ─── Clone repo if running via curl ──────────────────────────────────────────
REPO_URL="https://github.com/Applemoon/configs.git"
if [[ ! -f ".vimrc" ]]; then
  printf "Clone to? [~/Developer/configs]: " && read -r DIR
  DIR="${DIR:-$HOME/Developer/configs}"
  DIR="${DIR/#\~/$HOME}"
  git clone --recurse-submodules "$REPO_URL" "$DIR"
  cd "$DIR"
  exec bash install.sh
fi

# Absolute path to the repo — symlinks must point here, not at a relative path.
REPO_DIR="$(cd "$(dirname "$0")" && pwd)"

# ─── Homebrew ─────────────────────────────────────────────────────────────────
if ! command -v brew &>/dev/null; then
  info "Installing Homebrew..."
  /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
  # Add brew to PATH for this session (Apple Silicon: /opt/homebrew, Intel: /usr/local)
  for brew_path in /opt/homebrew/bin/brew /usr/local/bin/brew; do
    [[ -x "$brew_path" ]] && eval "$("$brew_path" shellenv)" && break
  done
fi

info "Updating Homebrew..."
brew update

# Upgrades too, but only what the Brewfile declares. A global `brew upgrade` would
# also touch everything installed outside this repo (work JDKs, ffmpeg, ...).
# Casks with auto_updates (Raycast, Ghostty, Karabiner, ...) are skipped.
info "Installing/upgrading packages from Brewfile..."
brew bundle

# ─── Fonts ────────────────────────────────────────────────────────────────────
info "Installing fonts..."
cp fonts/*.ttf ~/Library/Fonts/

# ─── Oh My Zsh ────────────────────────────────────────────────────────────────
# OMZ writes its own ~/.zshrc; we overwrite it with our symlink in the link step.
if [[ ! -d "$HOME/.oh-my-zsh" ]]; then
  info "Installing Oh My Zsh..."
  RUNZSH=no KEEP_ZSHRC=yes sh -c "$(curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh)"
else
  warn "Oh My Zsh is already installed — skipping"
fi

# ─── you-should-use plugin ─────────────────────────────────────────────────────
ZSH_CUSTOM="${ZSH_CUSTOM:-$HOME/.oh-my-zsh/custom}"
YOU_SHOULD_USE_DIR="$ZSH_CUSTOM/plugins/you-should-use"

if [[ ! -d "$YOU_SHOULD_USE_DIR" ]]; then
  info "Cloning you-should-use plugin..."
  git clone https://github.com/MichaelAquilina/zsh-you-should-use.git "$YOU_SHOULD_USE_DIR"
else
  warn "you-should-use is already installed — skipping"
fi

# ─── fzf-tab plugin (fzf menu instead of zsh tab cycling) ─────────────────────
FZF_TAB_DIR="$ZSH_CUSTOM/plugins/fzf-tab"

if [[ ! -d "$FZF_TAB_DIR" ]]; then
  info "Cloning fzf-tab plugin..."
  git clone --depth 1 https://github.com/Aloxaf/fzf-tab.git "$FZF_TAB_DIR"
else
  warn "fzf-tab is already installed — skipping"
fi

# ─── Git submodules (vim plugins) ──────────────────────────────────────────────
# Must run before linking ~/.vim so .vim/bundle/* are populated.
info "Updating submodules..."
git submodule sync
git submodule update --init --recursive

# ─── Symlinks ──────────────────────────────────────────────────────────────────
# Repo is the single source of truth: link configs into place instead of copying,
# so edits in the repo are live immediately and never drift.
link() {
  local src="$REPO_DIR/$1" dst="$2"
  mkdir -p "$(dirname "$dst")"
  if [[ "$(readlink "$dst" 2>/dev/null)" == "$src" ]]; then
    info "Already linked: $dst"
    return
  fi
  if [[ -e "$dst" || -L "$dst" ]]; then
    if [[ ! -e "${dst}.backup" ]]; then
      warn "Backing up $dst → ${dst}.backup"
      mv "$dst" "${dst}.backup"
    else
      rm -rf "$dst"   # backup already exists from a previous run
    fi
  fi
  ln -s "$src" "$dst"
  info "Linked: $dst → $src"
}

link ".zshrc"         "$HOME/.zshrc"
link ".p10k.zsh"      "$HOME/.p10k.zsh"
link ".vimrc"         "$HOME/.vimrc"
link ".vim"           "$HOME/.vim"
link "nvim"           "$HOME/.config/nvim"
link "karabiner.json" "$HOME/.config/karabiner/karabiner.json"
link "ghostty/config"  "$HOME/.config/ghostty/config"
link "ghostty/shaders" "$HOME/.config/ghostty/shaders"
link "agterm/ghostty.conf" "$HOME/.config/agterm/ghostty.conf"
link "agterm/keymap.conf"  "$HOME/.config/agterm/keymap.conf"
link "ccstatusline/settings.json" "$HOME/.config/ccstatusline/settings.json"
link "bin/ascii-cols"  "$HOME/.local/bin/ascii-cols"
link "bin/ask-codex"   "$HOME/.local/bin/ask-codex"
link "services/Open Claude Code in agterm.workflow" "$HOME/Library/Services/Open Claude Code in agterm.workflow"
link "services/New agterm Session Here.workflow" "$HOME/Library/Services/New agterm Session Here.workflow"

# ─── LaunchAgents ─────────────────────────────────────────────────────────────
# Copied, not linked: launchd reads the plist when the job is loaded, so a changed
# repo copy has to be reloaded anyway, and this step does both only when it differs.
for src in "$REPO_DIR"/launchd/*.plist; do
  label="$(basename "$src" .plist)"
  dst="$HOME/Library/LaunchAgents/$label.plist"
  if cmp -s "$src" "$dst"; then
    warn "LaunchAgent $label up to date — skipping"
  else
    mkdir -p "$HOME/Library/LaunchAgents"
    cp "$src" "$dst"
    launchctl bootout "gui/$(id -u)/$label" 2>/dev/null || true
    launchctl bootstrap "gui/$(id -u)" "$dst"
    info "Loaded LaunchAgent: $label"
  fi
done

# ─── ccstatusline (Claude Code status line, npm-only) ─────────────────────────
# Newest release at least 14 days old: it reads the Claude token from the keychain,
# so a hijacked release has time to be pulled before it lands here.
info "Installing/updating ccstatusline..."
npm install -g ccstatusline --before="$(date -v-14d +%Y-%m-%d)"

# ─── Vorssaint (menu bar toolkit) — settings live in UserDefaults, not a file ──
# Snapshot in the repo: `defaults export com.vorssaint.utils vorssaint/com.vorssaint.utils.plist`
# Imported only on a machine that has never run the app, so an existing setup is not overwritten.
if [[ -e "$HOME/Library/Preferences/com.vorssaint.utils.plist" ]]; then
  warn "Vorssaint already has preferences — skipping import"
else
  info "Importing Vorssaint settings..."
  defaults import com.vorssaint.utils "$REPO_DIR/vorssaint/com.vorssaint.utils.plist"
fi

# ─── .gitconfig (via include, keeps user's name/email intact) ───────────────────
GITCONFIG_PATH="$REPO_DIR/.gitconfig"
if grep -qxF "$GITCONFIG_PATH" < <(git config --global --get-all include.path 2>/dev/null); then
  warn ".gitconfig include already present — skipping"
else
  info "Adding include.path to ~/.gitconfig..."
  git config --global --add include.path "$GITCONFIG_PATH"
fi

# ─── macOS defaults ───────────────────────────────────────────────────────────
info "Applying macOS settings..."

defaults write NSGlobalDomain   AppleShowAllExtensions -bool true     # show all file extensions
defaults write com.apple.finder ShowPathbar            -bool true     # show path bar in Finder
defaults write com.apple.dock   show-recents           -bool false    # hide recent apps from Dock
defaults write com.apple.dock   orientation            -string "left" # Dock on the left

killall Finder || true
killall Dock || true

info "✓ Done! Run: source ~/.zshrc"
