#!/bin/bash
set -euo pipefail

aerospace=/opt/homebrew/bin/aerospace
app_id=${1:?Usage: focus-app.sh bundle-id [floating|oldest|newest]}
mode=${2:-}
window=$("$aerospace" list-windows --all --format '%{app-bundle-id} %{window-id}' |
  /usr/bin/awk -v app_id="$app_id" -v mode="$mode" '
    $1 == app_id && (!found || (mode == "oldest" && $2 + 0 < window + 0) || (mode == "newest" && $2 + 0 > window + 0)) {
      window = $2; found = 1
    }
    END { if (found) print window }
  ')

if [ -n "$window" ]; then
  if [ "$mode" = floating ]; then
    "$aerospace" layout --window-id "$window" floating
  fi
  "$aerospace" focus --window-id "$window"
else
  /usr/bin/open -b "$app_id"
fi
