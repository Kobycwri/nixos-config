#!/bin/sh
FILE="$HOME/Pictures/Screenshots/$(date +%Y-%m-%d-%H%M%S).png"
mkdir -p "$(dirname "$FILE")"
grim - | tee "$FILE" | wl-copy -t image/png
