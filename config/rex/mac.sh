#!/usr/bin/env bash
# Sourced by setup.sh and theme. Target the local server and never guess
# between Mac clients or let the CLI default to an attached iPad.
unset REX_SERVER REX_CLIENT REX_BLOCK
rx=(rex --autostart=false --timeout 3s)
client=$("${rx[@]}" client ls --json | jq -er '
  [.clients[] | select(.info.kind == "app" and .info.platform == "macos"
    and .connection_state == "connected")]
  | if length == 1 then .[0].client_id else error("expected one connected Rex Mac app") end
') || return 1
rex_do() { "${rx[@]}" -C "$client" "do" "$@"; }
