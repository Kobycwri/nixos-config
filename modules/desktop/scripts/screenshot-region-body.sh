#!/bin/sh
# The capture itself, sourced by screenshot-region.sh from wayfreeze's
# after-freeze shell -- not run directly. That shell supplies WAYFREEZE_PID and
# WAYFREEZE_SCRIPT_DIR and unfreezes the screen if this file exits early.
#
# grim must read the frozen frame while the overlay is up, so it writes raw PPM
# first; the overlay is then dismissed and pnmtopng encodes the PNG on a live
# screen. The temporary PPM lives on tmpfs, not in the screenshot folder.
#
# shellcheck source=modules/desktop/scripts/screenshot-common.sh
. "$WAYFREEZE_SCRIPT_DIR/screenshot-common.sh"

# slurp reads XCURSOR_SIZE itself; 36 restores the larger selector cursor.
GEOM=$(XCURSOR_SIZE=36 slurp) || GEOM=
[ -n "$GEOM" ] || exit 0

mkdir -p "$screenshot_dir" || exit 1
FILE=$(mktemp "$screenshot_dir/$(date +%Y-%m-%d-%H%M%S)-XXXX.png") || exit 1
RAW=$(mktemp "${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}/screenshot-XXXXXX.ppm") || {
	rm -f "$FILE"
	exit 1
}

screenshot_clear_clipboard

CAPTURED=0
if grim -g "$GEOM" -t ppm - >"$RAW" && [ -s "$RAW" ]; then
	CAPTURED=1
fi

# The pixels are in hand, so release the overlay before the slower steps. Drop
# the wrapper's unfreeze trap first so a later capture cannot unfreeze it again.
kill "$WAYFREEZE_PID" 2>/dev/null || pkill -x wayfreeze || true
trap - EXIT
trap 'rm -f "$RAW" "$FILE"' EXIT

if [ "$CAPTURED" = 0 ]; then
	screenshot_failed "grim produced no image"
	exit 1
fi

if ! pnmtopng -compression 6 "$RAW" >"$FILE" || ! png_complete "$FILE"; then
	screenshot_failed "could not encode the screenshot"
	exit 1
fi
rm -f "$RAW"
trap - EXIT

rc=0
wl-copy -t image/png <"$FILE" || rc=$?
screenshot_saved "$FILE" "$rc"
