#!/bin/sh
# Capture a region: freeze the screen, let slurp pick a rectangle, then save it
# and copy it. Bound to Print in home/programs/extra/hyprland.lua.
#
# The snippet below runs in the shell wayfreeze spawns later, not in this
# script, so the single quotes and the deferred $GEOM/$HOME are intended.
# shellcheck disable=SC2016
#
# The overlay is dismissed as soon as slurp returns, before the capture: grim
# spends almost all of its time PNG-encoding, and waiting for that with the
# screen still frozen made it linger for half a second after the mouse button
# came up. Layer surfaces are not animated here (the wayfreeze/selection rule
# in the Hyprland config disables it), so the frame caught right after the
# release is the frame that was frozen.
#
# The file is created by mktemp, which keeps the name unique when two shots
# fire in the same second, and it is removed again if grim fails, so a failed
# capture leaves no empty PNG and no empty clipboard.
wayfreeze --hide-cursor --after-freeze-cmd '
	GEOM=$(slurp) || GEOM=
	pkill -x wayfreeze
	[ -n "$GEOM" ] || exit 0

	DIR="$HOME/Pictures/Screenshots"
	mkdir -p "$DIR" || exit 1
	FILE=$(mktemp "$DIR/$(date +%Y-%m-%d-%H%M%S)-XXXX.png") || exit 1

	if grim -g "$GEOM" - > "$FILE" && [ -s "$FILE" ]; then
		wl-copy -t image/png < "$FILE" ||
			echo "screenshot: $FILE saved, copying to the clipboard failed" >&2
	else
		rm -f "$FILE"
		echo "screenshot: grim produced no image" >&2
		exit 1
	fi
'
