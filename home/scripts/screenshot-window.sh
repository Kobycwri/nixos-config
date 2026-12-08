#!/bin/sh
FILE="$HOME/Pictures/Screenshots/$(date +%Y-%m-%d-%H%M%S).png"
mkdir -p "$(dirname "$FILE")"
grimblast copysave active "$FILE"
