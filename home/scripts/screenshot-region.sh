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
# This script execs wayfreeze, so WAYFREEZE_PID is the overlay itself and the
# snippet can dismiss exactly this capture. `pkill -x wayfreeze` used to kill
# every instance, so a second shot started while one was open would unfreeze
# the first one's screen. The pkill stays only as a fallback for the case where
# wayfreeze does not survive as the exec'd process.
#
# The file is created by mktemp, which keeps the name unique when two shots
# fire in the same second, and it is removed again if grim fails or the file is
# incomplete, so a failed capture leaves no broken PNG and no empty clipboard.
# The result is reported with notify-send (the snippet inherits the session bus
# from wayfreeze); a cancelled selection exits quietly before that.
script_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd) || exit 1
export WAYFREEZE_PID=$$
export WAYFREEZE_SCRIPT_DIR="$script_dir"

exec wayfreeze --hide-cursor --after-freeze-cmd '
	# Whatever happens below, never leave the screen frozen.
	trap "kill \"$WAYFREEZE_PID\" 2>/dev/null || pkill -x wayfreeze" EXIT

	. "$WAYFREEZE_SCRIPT_DIR/screenshot-common.sh"

	GEOM=$(slurp) || GEOM=
	[ -n "$GEOM" ] || exit 0

	mkdir -p "$screenshot_dir" || exit 1
	FILE=$(mktemp "$screenshot_dir/$(date +%Y-%m-%d-%H%M%S)-XXXX.png") || exit 1

	CAPTURED=0
	if grim -g "$GEOM" -t png -l 1 - > "$FILE" && png_complete "$FILE"; then
		CAPTURED=1
	fi

	# The pixels are in hand, so release the overlay before the slower steps:
	# the clipboard copy and the notification belong on a live screen, and
	# their extra time should not be spent frozen. The trap is dropped with it,
	# so a shot taken right after this one cannot unfreeze it.
	kill "$WAYFREEZE_PID" 2>/dev/null || pkill -x wayfreeze || true
	trap - EXIT

	if [ "$CAPTURED" = 1 ]; then
		rc=0
		wl-copy -t image/png < "$FILE" || rc=$?
		screenshot_saved "$FILE" "$rc"
	else
		rm -f "$FILE"
		screenshot_failed "grim produced no image"
		exit 1
	fi
'
