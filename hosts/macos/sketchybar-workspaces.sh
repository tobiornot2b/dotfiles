#!/bin/bash

aerospace=/opt/homebrew/bin/aerospace
sketchybar=/etc/profiles/per-user/tobias.taschenberger/bin/sketchybar

focused=$($aerospace list-workspaces --focused) || exit 1
occupied=$($aerospace list-windows --all --format '%{workspace}') || exit 1
[ -n "$focused" ] || exit 1

args=()
for sid in 1 2 3 4 5 6 7 8 9; do
  if [ "$sid" = "$focused" ]; then
    args+=(--set "workspace.$sid" drawing=on background.drawing=on icon.highlight=on label.highlight=on icon.padding_left=6 label.padding_right=6 label.width=dynamic)
  elif printf '%s\n' "$occupied" | /usr/bin/grep -Fxq "$sid"; then
    args+=(--set "workspace.$sid" drawing=on background.drawing=off icon.highlight=off label.highlight=off icon.padding_left=0 label.padding_right=0 label.width=dynamic)
  else
    args+=(--set "workspace.$sid" drawing=off background.drawing=off icon.highlight=off label.highlight=off icon.padding_left=0 label.padding_right=0 label.width=dynamic)
  fi
done

"$sketchybar" "${args[@]}"
