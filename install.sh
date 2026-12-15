#!/usr/bin/env bash
# install.sh — bootstrap a fresh macOS or Linux (Ubuntu, WSL) machine from this dotfiles repo.
# Idempotent: safe to re-run. Existing files are backed up to *.bak.<timestamp>.
#
# Usage:
#   git clone <remote> ~/Dev/dotfiles
#   cd ~/Dev/dotfiles && ./install.sh [--work]
#
# --work links the work AGENTS variant for pi (default: home).

set -euo pipefail

DOT="${DOT:-$HOME/Dev/dotfiles}"
PI_VARIANT="home"
for arg in "$@"; do
  if [ "$arg" = "--work" ]; then PI_VARIANT="work"; fi
done
# Read by the Brewfile to pick per-machine casks. brew strips env vars without the HOMEBREW_ prefix.
if [ "$PI_VARIANT" = "work" ]; then export HOMEBREW_DOTFILES_WORK=1; fi
TS="$(date +%s)"
OS="$(uname -s)"
VSC_USER="$HOME/Library/Application Support/Code - Insiders/User"

if [ ! -d "$DOT" ]; then
  echo "ERROR: $DOT does not exist. Clone the repo there first." >&2
  exit 1
fi

log() { printf "→ %s\n" "$*"; }
warn() { printf "⚠ %s\n" "$*" >&2; }
ok() { printf "✓ %s\n" "$*"; }

# 1. Homebrew + Brewfile (Linux: linux-tools.sh) ------------------------------
if [ "$OS" = Linux ]; then
  bash "$DOT/linux-tools.sh"
else
  if ! command -v brew >/dev/null 2>&1; then
    log "Installing Homebrew..."
    /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
    eval "$(/opt/homebrew/bin/brew shellenv)"
  fi

  if [ -f "$DOT/Brewfile" ]; then
    log "Installing from Brewfile..."
    brew bundle --file="$DOT/Brewfile"
    ok "Brewfile applied"
  fi
fi

# 1.5 Office skills (~/.agents/skills/{pptx,docx,xlsx,pdf}) ------------------
# LibreOffice, pandoc and the npm packages come from the Brewfile / linux-tools.sh.
if command -v uv >/dev/null 2>&1; then
  uv tool list 2>/dev/null | grep -q '^markitdown ' || uv tool install -q 'markitdown[all]'
  # PyPI's "unimatrix" is an unrelated package with no executable; install from GitHub.
  uv tool list 2>/dev/null | grep -q '^unimatrix ' || uv tool install -q git+https://github.com/will8211/unimatrix
fi
# pipes-rs is not in Homebrew.
command -v cargo >/dev/null 2>&1 && ! command -v pipes-rs >/dev/null 2>&1 &&
  { cargo install -q --locked --git https://github.com/lhvy/pipes-rs || warn "pipes-rs install failed"; }
python3 -m pip install --user --break-system-packages -q \
  python-pptx python-docx openpyxl pypdf pdfplumber reportlab defusedxml lxml Pillow pandas &&
  ok "office skill python libs" || warn "office skill python libs failed"

# 2. Symlink helper ----------------------------------------------------------
link() {
  local src="$1" dst="$2"
  if [ ! -e "$src" ] && [ ! -L "$src" ]; then
    warn "skip: source missing $src"
    return
  fi
  if [ -L "$dst" ] && [ "$(readlink "$dst")" = "$src" ]; then
    ok "already linked: $dst"
    return
  fi
  if [ -e "$dst" ] || [ -L "$dst" ]; then
    warn "backing up: $dst → $dst.bak.$TS"
    mv "$dst" "$dst.bak.$TS"
  fi
  mkdir -p "$(dirname "$dst")"
  ln -s "$src" "$dst"
  ok "linked: $dst"
}

# 3. ~/ files (shell rcs, gitconfig, prompt) ---------------------------------
for f in .zshrc .zprofile .zshenv .bashrc .gitconfig .gitignore_global .p10k.zsh .zsh-colors.zsh; do
  [ -e "$DOT/home/$f" ] && link "$DOT/home/$f" "$HOME/$f"
done

# 3.5 zsh plugins (.zshrc sources these; not distributed via brew) -----------
ZSH_PLUGINS="$HOME/.zsh/plugins"
mkdir -p "$ZSH_PLUGINS"
clone_plugin() {
  local repo="$1" dir="$ZSH_PLUGINS/$2"
  if [ -d "$dir" ]; then ok "plugin present: $2"; else
    log "Cloning $2..."
    git clone --depth=1 "$repo" "$dir"
  fi
}
clone_plugin https://github.com/romkatv/powerlevel10k.git powerlevel10k
clone_plugin https://github.com/zdharma-continuum/fast-syntax-highlighting.git fast-syntax-highlighting
clone_plugin https://github.com/zsh-users/zsh-autosuggestions.git zsh-autosuggestions

# 4. ~/.config/* -------------------------------------------------------------
mkdir -p "$HOME/.config"
link "$DOT/config/nvim" "$HOME/.config/nvim"
# The session's server supplies Rex bindings, including for a Mac viewing winpc.
link "$DOT/config/rex/init.lua" "$HOME/.config/rex/init.lua"
# File by file: the rest of ~/.config/zed is Zed's own state (prompts, conversations).
[ "$OS" = Darwin ] && for f in settings.json keymap.json tasks.json debug.json themes/dotfiles.json; do
  link "$DOT/config/zed/$f" "$HOME/.config/zed/$f"
done
# The kitty workspace layer is its own repo, cloned beside this one. It is edited there, so an
# existing clone is left as it is.
KW="${KITTY_WORKSPACES:-$(dirname "$DOT")/kitty-workspaces}"
if [ ! -d "$KW/.git" ]; then
  git clone -q https://github.com/AnshulJ98/kitty-workspaces "$KW" || warn "kitty-workspaces clone failed"
fi
link "$KW/config/kitty" "$HOME/.config/kitty"
[ "$OS" = Darwin ] && link "$DOT/config/aerospace" "$HOME/.config/aerospace"
[ "$OS" = Darwin ] && link "$DOT/config/borders" "$HOME/.config/borders"
link "$DOT/config/yazi" "$HOME/.config/yazi"
link "$DOT/config/fontconfig" "$HOME/.config/fontconfig"
# WSL: Office downloads Aptos per Windows user, outside /mnt/c/Windows/Fonts.
for cf in /mnt/c/Users/*/AppData/Local/Microsoft/FontCache/4/CloudFonts; do
  [ -d "$cf" ] || continue
  mkdir -p "$HOME/.local/share/fonts" && ln -sfn "$cf" "$HOME/.local/share/fonts/ms-cloud" && ok "linked: Office cloud fonts"
  break
done
# Hunk reuses the yazi syntax theme and the lazygit palette.
link "$DOT/config/hunk" "$HOME/.config/hunk"
# One directory per theme. `theme <name>` repoints config/themes/current, and kitty, git,
# lazygit, yazi, hunk, Marta, borders and the kitty pickers read their colours through it.
link "$DOT/config/themes" "$HOME/.config/themes"
# Initialise before tools resolve their theme files, without reloading running apps.
[ -e "$DOT/config/themes/current" ] || ln -sfn midnightvoid "$DOT/config/themes/current"
link "$DOT/config/themes/theme" "$HOME/.local/bin/theme"
# zmx session switcher for any terminal: ssh -t host '~/.local/bin/zmx-pick' (iPad, WSL).
link "$KW/config/zmx/zmx-pick" "$HOME/.local/bin/zmx-pick"
# agent-browser with its own profile; `agb --brave` drives the real Brave in emergencies.
# Mac only: winpc runs agent-browser against its Brave service (durable-agent/browser).
[ "$OS" = Darwin ] && link "$DOT/config/agent-browser/agb" "$HOME/.local/bin/agb"
link "$DOT/config/btop/btop.conf" "$HOME/.config/btop/btop.conf"
mkdir -p "$HOME/.config/btop/themes"
ln -sfn "$HOME/.config/themes/current/btop.theme" "$HOME/.config/btop/themes/current.theme"
link "$DOT/config/imagemagick" "$HOME/.config/ImageMagick"
link "$DOT/config/cava/config" "$HOME/.config/cava/config"
link "$DOT/config/fastfetch" "$HOME/.config/fastfetch"
mkdir -p "$HOME/.config/cava/themes"
ln -sfn "$HOME/.config/themes/current/cava.theme" "$HOME/.config/cava/themes/current"
# Git hooks guarding auto runs: home/.gitconfig's init.templateDir points at the template,
# husky repos source the init.sh. Existing repos need: git-hooks-install <repo>...
link "$DOT/config/git/template" "$HOME/.config/git/template"
link "$DOT/config/husky/init.sh" "$HOME/.config/husky/init.sh"
link "$DOT/config/git/bin/auto-guard" "$HOME/.local/bin/auto-guard"
link "$DOT/config/git/bin/commit-marks" "$HOME/.local/bin/commit-marks"
link "$DOT/config/git/bin/git-hooks-install" "$HOME/.local/bin/git-hooks-install"
# worktrunk config; worktree-setup is its post-start hook and the post-checkout stub's target.
link "$DOT/config/worktrunk/config.toml" "$HOME/.config/worktrunk/config.toml"
link "$DOT/config/git/bin/worktree-setup" "$HOME/.local/bin/worktree-setup"
# Format and lint with the nvim config's tables, from any directory; githooks/pre-commit runs it.
link "$DOT/config/nvim/bin/nvfmt" "$HOME/.local/bin/nvfmt"
# lazygit ignores ~/.config on macOS unless XDG_CONFIG_HOME is set, and its
# folder also holds state.yml, so link the file.
if [ "$OS" = Darwin ]; then
  link "$DOT/config/lazygit/config.yml" "$HOME/Library/Application Support/lazygit/config.yml"
else
  link "$DOT/config/lazygit/config.yml" "$HOME/.config/lazygit/config.yml"
fi
# delta reads syntax themes from bat's cache; each theme's delta.gitconfig names its own.
# Replace only our old link: one dangling theme makes bat skip the whole folder.
old_bat="$HOME/.config/bat/themes/bearded-hc-midnightvoid.tmTheme"
if [ -L "$old_bat" ] && [ "$(readlink "$old_bat")" = "$DOT/config/yazi/bearded-hc-midnightvoid.tmTheme" ]; then
  link "$DOT/config/themes/midnightvoid/syntax.tmTheme" "$old_bat"
fi
# A theme deleted from the repo leaves its links dangling; remove ours and nobody else's.
for l in "$HOME/.config/bat/themes"/*.tmTheme "$HOME/.local/share/vicinae/themes"/*.toml; do
  if [ -L "$l" ] && [ ! -e "$l" ]; then
    case "$(readlink "$l")" in "$DOT"/config/themes/*) rm "$l" ;; esac
  fi
done
for t in "$DOT"/config/themes/*/syntax.tmTheme; do
  n=$(basename "$(dirname "$t")")
  [ "$n" = current ] || link "$t" "$HOME/.config/bat/themes/$n.tmTheme"
done
link "$DOT/config/themes/current/syntax.tmTheme" "$HOME/.config/bat/themes/current.tmTheme"
if command -v bat >/dev/null 2>&1; then
  bat cache --build >/dev/null || warn "bat cache build failed — run: bat cache --build"
fi
if [ "$OS" = Darwin ]; then
  # Marta's folder also holds plugin state, so link its files, not the folder.
  # conf.marco can't hold comments (Marco rejects // and /* */ and falls back to
  # defaults). Its F11 runs a Rex gadget because environment.terminal only
  # accepts Terminal or iTerm.
  MARTA="$HOME/Library/Application Support/org.yanex.marta"
  link "$DOT/config/marta/conf.marco" "$MARTA/conf.marco"
  link "$DOT/config/marta/favorites.marco" "$MARTA/favorites.marco"
  for theme in "$DOT"/config/marta/Themes/*; do
    link "$theme" "$MARTA/Themes/$(basename "$theme")"
  done
  link "/Applications/Marta.app/Contents/Resources/launcher" "$HOME/.local/bin/marta"
  # Vicinae rewrites settings.json from its GUI, so only base.json and themes are
  # symlinked; settings.json is seeded once to import base.json.
  link "$DOT/config/vicinae/base.json" "$HOME/.config/vicinae/base.json"
  for t in "$DOT"/config/themes/*/vicinae.toml; do
    n=$(basename "$(dirname "$t")")
    [ "$n" = current ] || link "$t" "$HOME/.local/share/vicinae/themes/$n.toml"
  done
  VICINAE_SETTINGS="$HOME/.config/vicinae/settings.json"
  if [ ! -f "$VICINAE_SETTINGS" ]; then
    printf '{\n  "imports": ["base.json"]\n}\n' >"$VICINAE_SETTINGS"
    ok "seeded: $VICINAE_SETTINGS"
  elif ! grep -q '"base.json"' "$VICINAE_SETTINGS"; then
    warn "$VICINAE_SETTINGS does not import base.json — add \"imports\": [\"base.json\"]"
  fi
  bash "$DOT/config/vicinae/install-raycast-extensions.sh" || warn "Vicinae Raycast extensions partially installed: re-run config/vicinae/install-raycast-extensions.sh"
fi
bash "$DOT/config/imagemagick/check.sh" || warn "ImageMagick cannot decode SVG — see config/imagemagick/delegates.xml"

# 5. ~/.agents/* -------------------------------------------------------------
mkdir -p "$HOME/.agents"
# My skills are their own repo, cloned beside this one. It is edited there, so an
# existing clone is left as it is.
SKILLS="${SKILLS:-$(dirname "$DOT")/agent-skills}"
if [ ! -d "$SKILLS/.git" ]; then
  git clone -q https://github.com/AnshulJ98/agent-skills "$SKILLS" || warn "agent-skills clone failed"
fi
link "$SKILLS" "$HOME/.agents/skills"
# Anthropic's skills (Apache 2.0) are fetched from Anthropic's own repo and linked into
# that folder (its .gitignore names them), so they track Anthropic's latest.
# Re-running install.sh pulls their updates.
AS="$HOME/.local/share/anthropic-skills"
ANTHROPIC_SKILLS=(pptx docx xlsx pdf skill-creator)
if [ -d "$AS/.git" ]; then
  git -C "$AS" pull -q --ff-only && ok "anthropic-skills $(git -C "$AS" log -1 --format=%h)" || warn "anthropic-skills pull failed"
else
  git clone -q --depth 1 --filter=blob:none --sparse https://github.com/anthropics/skills "$AS" || warn "anthropic-skills clone failed"
fi
if [ -d "$AS/.git" ] && [ -d "$SKILLS" ]; then
  git -C "$AS" sparse-checkout set "${ANTHROPIC_SKILLS[@]/#/skills/}"
  for s in "${ANTHROPIC_SKILLS[@]}"; do link "$AS/skills/$s" "$SKILLS/$s"; done
fi

# 5.5 ~/.pi/agent (pi coding agent) -------------------------------------------
git -C "$DOT" config core.hooksPath githooks
bash "$DOT/config/pi/build-agents.sh" --check || warn "pi AGENTS files drifted from fragments — run config/pi/build-agents.sh"
mkdir -p "$HOME/.pi/agent"
if [ "$PI_VARIANT" = "work" ]; then
  link "$DOT/config/pi/AGENTS.work.md" "$HOME/.pi/agent/AGENTS.md"
else
  link "$DOT/config/pi/AGENTS.md" "$HOME/.pi/agent/AGENTS.md"
fi
link "$DOT/config/pi/settings.json" "$HOME/.pi/agent/settings.json"
link "$DOT/config/pi/keybindings.json" "$HOME/.pi/agent/keybindings.json"
link "$DOT/config/pi/web-search.json" "$HOME/.pi/agent/web-search.json" # pi-web-access: deferred tools, result cap
mkdir -p "$HOME/.pi/agent/pi-blackhole"                                 # pi-blackhole keeps its state beside the config
link "$DOT/config/pi/pi-blackhole-config.json" "$HOME/.pi/agent/pi-blackhole/pi-blackhole-config.json"
link "$DOT/config/pi/bin" "$HOME/.pi/agent/bin" # scout wrapper, referenced by AGENTS.md
link "$DOT/config/pi/themes" "$HOME/.pi/agent/themes"
# Ensure pi has its active file even on a re-run with an existing current link.
active=$(basename "$(readlink "$DOT/config/themes/current")")
link "$DOT/config/themes/$active/pi.json" "$HOME/.pi/agent/themes/current.json"
mkdir -p "$HOME/.pi/agent/skills-local" # settings.json names it; pi does not create it
# typescript for verify.sh's type check, pinned in config/pi/dev/package.json; pi loads none of it.
if ! command -v npm >/dev/null 2>&1; then
  warn "no npm — run 'npm ci' in config/pi/dev before config/pi/verify.sh"
elif ! npm --prefix "$DOT/config/pi/dev" ci --silent; then
  warn "npm ci failed in config/pi/dev — verify.sh's type check will fail"
fi
# memory.md lives in the private memory repo (dotfiles is public), synced every 10 min.
# Personal config only: a work machine keeps a plain local ~/.pi/agent/memory.md.
if [ "$PI_VARIANT" != home ]; then
  log "skip: memory repo and memory-sync are home-only (--work)"
elif [ -f "$HOME/Dev/memory/memory.md" ]; then
  link "$HOME/Dev/memory/memory.md" "$HOME/.pi/agent/memory.md"
  if [ "$OS" = Darwin ]; then
    link "$DOT/config/memory/com.anshulj.memory-sync.plist" "$HOME/Library/LaunchAgents/com.anshulj.memory-sync.plist"
    launchctl bootstrap "gui/$(id -u)" "$HOME/Library/LaunchAgents/com.anshulj.memory-sync.plist" 2>/dev/null || true
  else
    link "$DOT/config/memory/memory-sync.service" "$HOME/.config/systemd/user/memory-sync.service"
    link "$DOT/config/memory/memory-sync.timer" "$HOME/.config/systemd/user/memory-sync.timer"
    systemctl --user daemon-reload && systemctl --user enable --now memory-sync.timer || warn "memory-sync timer not enabled"
  fi
else
  warn "skip: no ~/Dev/memory (git clone https://github.com/AnshulJ98/memory.git ~/Dev/memory)"
fi

# 6. VSCode (macOS-specific paths) -------------------------------------------
# Insiders' files are the source; stable VS Code shares them.
[ "$OS" = Darwin ] && for user_dir in "$VSC_USER" "$HOME/Library/Application Support/Code/User"; do
  mkdir -p "$user_dir"
  for item in settings.json keybindings.json snippets css; do
    [ -e "$DOT/vscode-insiders/$item" ] && link "$DOT/vscode-insiders/$item" "$user_dir/$item"
  done
done

# 7. Post-install: bootstrap nvim plugins + mason tools ----------------------
if command -v nvim >/dev/null 2>&1; then
  log "Bootstrapping nvim plugins (headless)..."
  # vim.pack.add installs whatever is missing during the first start.
  nvim --headless "+qa" || warn "Plugin install reported errors — open nvim and read :messages"
  log "Bootstrapping Mason tools (headless)..."
  # Tool list comes from mason-tool-installer in config/nvim/lua/config/lsp.lua.
  nvim --headless "+MasonToolsInstallSync" "+qa" || warn "Mason install partial — run :Mason interactively"
  ok "nvim bootstrapped"
fi

# package.toml pins each yazi plugin by rev and hash; plugins/ is gitignored.
if command -v ya >/dev/null 2>&1; then
  if ya pkg install; then ok "yazi plugins installed"; else warn "yazi plugin install failed — run: ya pkg install"; fi
fi

cat <<'EOF'

══════════════════════════════════════════════════════════════════════
✓ Bootstrap complete.

Remaining manual steps (not automatable):
  • Generate SSH keys:        `ssh-keygen -t ed25519`
  • Sign into GitHub:         `gh auth login`

Backups of replaced files are in *.bak.<timestamp> next to each.
══════════════════════════════════════════════════════════════════════
EOF
