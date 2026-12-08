#!/bin/bash
# XMonad-style scratchpad: toggle an app's window between the focused
# workspace (floating) and a hidden workspace that has no keybinding.
set -euo pipefail

aerospace=/opt/homebrew/bin/aerospace
app_id=${1:?Usage: scratchpad.sh bundle-id}
hidden_ws=scratchpad

find_window() {
  "$aerospace" list-windows --all --format '%{app-bundle-id} %{window-id} %{workspace}' |
    /usr/bin/awk -v app_id="$app_id" '$1 == app_id { print $2, $3; exit }'
}

read -r window window_ws <<<"$(find_window)" || true

if [ -z "${window:-}" ]; then
  # Not running: launch it; on-window-detected makes it float on the current workspace.
  /usr/bin/open -b "$app_id"
  exit 0
fi

focused_ws=$("$aerospace" list-workspaces --focused)
focused_window=$("$aerospace" list-windows --focused --format '%{window-id}' 2>/dev/null || true)

if [ "$window_ws" = "$focused_ws" ] && [ "$window" = "$focused_window" ]; then
  # Visible and focused: send it away.
  "$aerospace" move-node-to-workspace --window-id "$window" "$hidden_ws"
else
  # Hidden or elsewhere: bring it here, float it and focus it.
  if [ "$window_ws" != "$focused_ws" ]; then
    "$aerospace" move-node-to-workspace --window-id "$window" "$focused_ws"
  fi
  "$aerospace" layout --window-id "$window" floating >/dev/null 2>&1 || true
  "$aerospace" focus --window-id "$window"
fi
