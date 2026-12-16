#!/bin/sh
# Uses installed Neovim plugins without starting servers or making network calls.
set -eu
cd "$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)/../.."
nvim --headless -u NONE -l config/nvim/tests/lsp.lua
nvim --headless -u NONE -l config/nvim/tests/files.lua
nvim --headless -u NONE -l config/nvim/tests/outline.lua
nvim --headless -u NONE -l config/nvim/tests/themes.lua
nvim --headless -u NONE -l config/nvim/tests/statusline.lua
nvim --headless -u NONE -l config/nvim/tests/zoom.lua
nvim --headless -u NONE -l config/nvim/tests/bufremove.lua
nvim --headless -u NONE -l config/nvim/tests/mini_extras.lua
nvim --headless -u NONE -l config/nvim/tests/picker.lua
nvim --headless -u NONE -l config/nvim/tests/markdown.lua
nvim --headless -u NONE -l config/nvim/tests/markdown_reading.lua
nvim --headless -u NONE -l config/nvim/tests/markdown_images.lua
state=$(mktemp -d)
XDG_STATE_HOME=$state nvim --headless -u NONE -l config/nvim/tests/markdown_blank.lua
rm -rf "$state"
nvim --headless -u NONE -l config/nvim/tests/syntax.lua
nvim --headless -u NONE -l config/nvim/tests/vscode.lua
# Zed runs on the Mac, including for SSH projects.
if [ "$(uname -s)" = Darwin ]; then
  node --test config/zed/keymap.test.mjs
  nvim --headless -i NONE -n -l config/zed/leader-check.lua
  python3 config/zed/gen_zed_themes.py --check
fi
# bin/nvfmt, against the installed config.
node --test config/nvim/tests/nvfmt.test.ts
