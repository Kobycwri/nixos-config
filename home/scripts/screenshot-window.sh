#!/bin/sh
# Capture the focused window with grimblast, save it and copy it.
# Bound to SUPER+Print in home/programs/extra/hyprland.lua.
FILE="$HOME/Pictures/Screenshots/$(date +%Y-%m-%d-%H%M%S).png"
mkdir -p "$(dirname "$FILE")"
grimblast copysave active "$FILE"
