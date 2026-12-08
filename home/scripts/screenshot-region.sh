#!/bin/sh
wayfreeze --hide-cursor --after-freeze-cmd '
	if GEOM=$(slurp) && [ -n "$GEOM" ]; then
		FILE="$HOME/Pictures/Screenshots/$(date +%Y-%m-%d-%H%M%S).png"
		mkdir -p "$(dirname "$FILE")"
		grim -g "$GEOM" - | tee "$FILE" | wl-copy -t image/png
	fi
	pkill -x wayfreeze
'
