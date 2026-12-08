#!/bin/sh
# Capture a region: freeze the screen, let slurp pick a rectangle, then save it
# and copy it. Bound to Print in home/programs/extra/hyprland.lua.
#
# The snippet below runs in the shell wayfreeze spawns later, not in this
# script, so the single quotes and the deferred $GEOM/$HOME are intended.
# shellcheck disable=SC2016
wayfreeze --hide-cursor --after-freeze-cmd '
	if GEOM=$(slurp) && [ -n "$GEOM" ]; then
		FILE="$HOME/Pictures/Screenshots/$(date +%Y-%m-%d-%H%M%S).png"
		mkdir -p "$(dirname "$FILE")"
		grim -g "$GEOM" - | tee "$FILE" | wl-copy -t image/png
	fi
	pkill -x wayfreeze
'
