#!/bin/sh
# Capture a region: freeze the screen, let slurp pick a rectangle, then save it
# and copy it. Bound to Print in home/programs/extra/hyprland.lua.
#
# The snippet below runs in the shell wayfreeze spawns later, not in this
# script, so the single quotes and the deferred $GEOM/$HOME are intended.
# shellcheck disable=SC2016
#
# grim has to run while the overlay is still up: wayfreeze shows the snapshot as
# a layer surface, so the composited frame grim reads is the frozen image the
# user picked from. Dismissing the overlay first (done here once, to stop the
# freeze lingering) instead captures the live screen a few milliseconds later,
# which is wrong as soon as anything in the region is moving or repainting.
#
# The price of capturing first is that the freeze lasts through the PNG encode,
# and grim spends nearly all of its time encoding: ~380 ms for a 3840x2160
# region at the default level 6 against ~275 ms at level 1. Level 1 is used for
# that reason; the file is roughly half again as large, which is cheap next to a
# quarter second of frozen screen. Unfreezing mid-encode would need a raw grab
# plus a converter, and none is installed.
#
# The file is created by mktemp, which keeps the name unique when two shots
# fire in the same second, and it is removed again if grim fails, so a failed
# capture leaves no empty PNG and no empty clipboard. The result is reported with
# notify-send (the snippet inherits the session bus from wayfreeze); a cancelled
# selection exits quietly before that.
wayfreeze --hide-cursor --after-freeze-cmd '
	# Whatever happens below, never leave the screen frozen.
	trap "pkill -x wayfreeze" EXIT

	GEOM=$(slurp) || GEOM=
	[ -n "$GEOM" ] || exit 0

	DIR="$HOME/Pictures/Screenshots"
	mkdir -p "$DIR" || exit 1
	FILE=$(mktemp "$DIR/$(date +%Y-%m-%d-%H%M%S)-XXXX.png") || exit 1

	CAPTURED=0
	if grim -g "$GEOM" -t png -l 1 - > "$FILE" && [ -s "$FILE" ]; then
		CAPTURED=1
	fi

	# The pixels are in hand, so release the overlay before the slower steps:
	# the clipboard copy and the notification belong on a live screen, and
	# their extra time should not be spent frozen. The trap is dropped with it,
	# so a shot taken right after this one cannot be unfrozen by the old trap.
	pkill -x wayfreeze || true
	trap - EXIT

	if [ "$CAPTURED" = 1 ]; then
		if wl-copy -t image/png < "$FILE"; then
			NOTE="$(basename "$FILE") — copied to clipboard"
		else
			echo "screenshot: $FILE saved, copying to the clipboard failed" >&2
			NOTE="$(basename "$FILE") — clipboard copy failed"
		fi
		notify-send -a Screenshot -i "$FILE" "Screenshot saved" "$NOTE" 2>/dev/null || true
	else
		rm -f "$FILE"
		echo "screenshot: grim produced no image" >&2
		notify-send -a Screenshot -u critical "Screenshot failed" "grim produced no image" 2>/dev/null || true
		exit 1
	fi
'
