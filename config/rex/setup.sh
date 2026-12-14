#!/usr/bin/env bash
# Explicit Mac preferences only. install.sh links the server config separately.
set -euo pipefail

if [ "$#" -ne 0 ] || [ "$(uname -s)" != Darwin ]; then
  echo "Usage: bash config/rex/setup.sh (Mac only, with Rex open and Remote Control enabled)" >&2
  exit 1
fi
# mac.sh is checked separately; its path follows the checkout.
# shellcheck source=/dev/null
. "$(dirname "$(realpath "$0")")/mac.sh"

setting() {
  rex_do "client.setting.$1" "value=$2" || {
    echo "Rex: could not set $1; check Settings > General > Remote Control" >&2
    return 1
  }
}

setting terminal.typography.font "Iosevka Term"
setting terminal.typography.style Medium
setting terminal.typography.size 18
setting terminal.typography.line_height 50
setting terminal.advanced_fonts.fallback_fonts "Iosevka Nerd Font"
setting terminal.advanced_fonts.smoothing true
setting terminal.advanced_fonts.ligatures false
setting terminal.advanced_fonts.character_spacing 0
setting terminal.cursor.style bar
setting terminal.keyboard.option sends_alt
setting terminal.scrolling.smooth true

setting interface.toolbar.layout left
setting interface.toolbar.auto_hide_toolbar always_show
setting interface.panes.density compact
setting interface.panes.headers always_show
setting interface.pane_padding.vertical 4
setting interface.splits_focus.focus_follows_mouse true
setting interface.active_panes.active_border false
setting interface.tabs.count 2
setting interface.appearance.tint true
setting themes.light.extended_palette true
setting themes.dark.extended_palette true

# Cmd+P's combined search is still experimental in Rex for Mac 1.0.0.
setting developer.mode.enabled true
setting developer.experimental.new_quick_switcher true
echo "Rex: Mac settings applied."
