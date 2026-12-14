#!/usr/bin/env bash
set -euo pipefail

dir=${1:-}
[ -n "$dir" ] || exit 0
[ -d "$dir" ] || dir=$(dirname -- "$dir")

if [ -n "${REX_BLOCK:-}" ]; then
  # Rex 1.0.1: window new alone changes server focus, not the visible tab.
  # Use the source pane's owner on this server, including on winpc.
  pane=$(rex block inspect "$REX_BLOCK" --json)
  session=$(jq -er '.session_id' <<<"$pane")
  client=$(jq -er '.block.owner // error("No Rex client owns the Yazi pane")' <<<"$pane")
  window=$(rex window new -s "$session" -c "$dir" --focus=false --json | jq -er '.window_id')
  exec rex -C "$client" "do" session.select "session_id=$session" "window_id=$window"
elif [ -n "${KITTY_WINDOW_ID:-}" ]; then
  exec kitten @ launch --match "id:$KITTY_WINDOW_ID" --source-window "id:$KITTY_WINDOW_ID" \
    --add-to-session . --type=tab --cwd "$dir" >/dev/null
else
  echo "Alt+T needs a Rex or kitty pane" >&2
  exit 1
fi
