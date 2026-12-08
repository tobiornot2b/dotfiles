#!/bin/bash
# Toggle between SketchyBar and the native macOS menu bar.
set -euo pipefail

sketchybar=/etc/profiles/per-user/tobias.taschenberger/bin/sketchybar

native_hidden=$(/usr/bin/osascript -e 'tell application "System Events" to tell dock preferences to get autohide menu bar')

if [ "$native_hidden" = "true" ]; then
  # Show the Apple menu bar, hide SketchyBar.
  "$sketchybar" --bar hidden=on
  /usr/bin/osascript -e 'tell application "System Events" to tell dock preferences to set autohide menu bar to false'
else
  # Back to SketchyBar.
  /usr/bin/osascript -e 'tell application "System Events" to tell dock preferences to set autohide menu bar to true'
  "$sketchybar" --bar hidden=off
fi
