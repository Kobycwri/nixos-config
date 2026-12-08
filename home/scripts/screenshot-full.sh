#!/bin/sh
# Capture every output, save it to ~/Pictures/Screenshots and copy it.
# Bound to ALT+Print in home/programs/extra/hyprland.lua.
FILE="$HOME/Pictures/Screenshots/$(date +%Y-%m-%d-%H%M%S).png"
mkdir -p "$(dirname "$FILE")"
grim - | tee "$FILE" | wl-copy -t image/png
