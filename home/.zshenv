[ -f "$HOME/.cargo/env" ] && . "$HOME/.cargo/env"
# Non-interactive ssh (scripts and agents running ssh host CMD) reads only this file.
[[ ":$PATH:" == *":$HOME/.local/bin:"* ]] || export PATH="$HOME/.local/bin:$PATH"

# Expose default Node and npm globals without sourcing nvm.sh.
export NVM_DIR="$HOME/.nvm"
_path_add_default_node() {
  [[ -r "$NVM_DIR/alias/default" ]] || return 0
  local default="$(<"$NVM_DIR/alias/default")"
  [[ -n "$default" ]] || return 0
  # A partial version such as v26 selects the highest matching install.
  local -a bins=("$NVM_DIR/versions/node/v${default#v}"*/bin(Nn))
  if (( $#bins )) && [[ ":$PATH:" != *":${bins[-1]}:"* ]]; then
    export PATH="${bins[-1]}:$PATH"
  fi
}

# Interactive shells set PATH in .zshrc; ssh and Rex may never read it.
if [[ ! -o interactive ]]; then
  [[ ":$PATH:" == *":$HOME/bin:"* ]] || export PATH="$HOME/bin:$PATH"
  _path_add_default_node
  unfunction _path_add_default_node
fi
# Headless soffice (office skills) on the Mac sees only its bundled fonts unless
# FONTCONFIG_FILE names a config; ours adds Office's fonts (Aptos) to Homebrew's.
[[ -f /opt/homebrew/etc/fonts/fonts.conf ]] && export FONTCONFIG_FILE="$HOME/.config/fontconfig/fonts.conf"

# Settings for programs, not the prompt: here so commands that Rex starts through a
# login shell (rex window new -- pi) get them; that shell skips .zshrc.
export EDITOR='nvim'

# Pi. Anthropic prompt-cache TTL: "long" requests 1h retention on models that
# support it, else falls back to the default 5m (pi-ai anthropic-messages.js).
export PI_CACHE_RETENTION=long
# ask_user: open oversized context fully expanded instead of collapsed.
export PI_ASK_USER_CONTEXT_EXPANDED=true
# ask_user: render in-place; the overlay compositor cannot draw over inline
# terminal images (edlsh/pi-ask-user#8).
export PI_ASK_USER_DISPLAY_MODE=inline

# Homebrew's ImageMagick has no librsvg delegate, so it decodes SVG with its
# internal MSVG renderer and dies on @font-face fonts (any ImageMagick consumer of SVG).
# ~/.config/ImageMagick is searched AFTER the Homebrew config, so the override
# there only wins from this path. See config/imagemagick/delegates.xml.
export MAGICK_CONFIGURE_PATH="$HOME/.config/ImageMagick"

# lazygit merges the active theme's colours over its own config; `theme <name>` switches themes.
export LG_CONFIG_FILE="$HOME/Library/Application Support/lazygit/config.yml,$HOME/.config/themes/current/lazygit.yml"

# rexpad: one scale for every viewer, including those in panes Rex starts.
export REXPAD_SCALE=2
if [[ -f "$HOME/Library/Fonts/IosevkaNerdFont-Regular.ttf" ]]; then
  export REXPAD_FONT="$HOME/Library/Fonts/IosevkaNerdFont-Regular.ttf"
elif [[ -f "$HOME/.local/share/fonts/IosevkaNerdFont-Regular.ttf" ]]; then
  export REXPAD_FONT="$HOME/.local/share/fonts/IosevkaNerdFont-Regular.ttf"
elif [[ -f "$HOME/.local/share/fonts/Inter-Regular.otf" ]]; then
  export REXPAD_FONT="$HOME/.local/share/fonts/Inter-Regular.otf"
else
  unset REXPAD_FONT
fi
if [[ -f "$HOME/Library/Fonts/IosevkaNerdFont-Bold.ttf" ]]; then
  export REXPAD_FONT_BOLD="$HOME/Library/Fonts/IosevkaNerdFont-Bold.ttf"
elif [[ -f "$HOME/.local/share/fonts/IosevkaNerdFont-Bold.ttf" ]]; then
  export REXPAD_FONT_BOLD="$HOME/.local/share/fonts/IosevkaNerdFont-Bold.ttf"
elif [[ -f "$HOME/.local/share/fonts/Inter-Bold.otf" ]]; then
  export REXPAD_FONT_BOLD="$HOME/.local/share/fonts/Inter-Bold.otf"
else
  unset REXPAD_FONT_BOLD
fi
