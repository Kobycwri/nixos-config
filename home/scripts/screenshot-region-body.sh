#!/bin/sh
# The capture itself, sourced by screenshot-region.sh from wayfreeze's
# after-freeze shell -- not run directly. That shell inherits WAYFREEZE_PID and
# WAYFREEZE_SCRIPT_DIR, and the wrapper has already installed the trap that
# unfreezes the screen if this file exits.
#
# grim has to run while the overlay is still up: wayfreeze shows the snapshot as
# a layer surface, so the composited frame grim reads is the frozen image the
# user picked from. Dismissing the overlay first (done below, once the pixels
# are in hand) instead captures the live screen a few milliseconds later, which
# is wrong as soon as anything in the region is moving or repainting.
#
# The freeze must not last through the PNG encode: grim spends nearly all of its
# time compressing (hundreds of milliseconds for a full 3840x2160 region, more
# under load). grim writes an uncompressed PPM into the runtime directory
# instead, so the grab finishes quickly, and the overlay is dismissed before
# pnmtopng compresses the PPM into the final PNG and wl-copy copies it. The PPM
# is temporary and lives on tmpfs, not in the screenshot folder, so the frozen
# step does not wait on the disk.
#
# The file is created by mktemp, which keeps the name unique when two shots fire
# in the same second, and it is removed again if grim fails or the file is
# incomplete, so a failed capture leaves no broken PNG. The old clipboard is
# cleared once a selection is made, before grim starts, so a quick paste during
# the encode or wl-copy cannot send the previous screenshot. The result is
# reported with notify-send (this shell inherits the session bus from
# wayfreeze); a cancelled selection exits quietly before the clipboard is
# touched.
#
# shellcheck source=home/scripts/screenshot-common.sh
. "$WAYFREEZE_SCRIPT_DIR/screenshot-common.sh"

# slurp reads XCURSOR_SIZE itself; 36 restores the larger selector cursor
# without exporting it to XWayland clients as the old session-wide override did.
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

# The pixels are in hand, so release the overlay before the slower steps: the
# PNG encode, clipboard copy and notification belong on a live screen. The trap
# is dropped with it, so a shot taken right after this one cannot unfreeze it.
kill "$WAYFREEZE_PID" 2>/dev/null || pkill -x wayfreeze || true
trap - EXIT
# From here the overlay is gone; clean up the raw file if this shell is
# interrupted before the PNG is encoded.
trap 'rm -f "$RAW"' EXIT

if [ "$CAPTURED" = 0 ]; then
	rm -f "$RAW" "$FILE"
	screenshot_failed "grim produced no image"
	exit 1
fi

if ! pnmtopng -compression 6 "$RAW" >"$FILE" || ! png_complete "$FILE"; then
	rm -f "$RAW" "$FILE"
	screenshot_failed "could not encode the screenshot"
	exit 1
fi
rm -f "$RAW"

rc=0
wl-copy -t image/png <"$FILE" || rc=$?
screenshot_saved "$FILE" "$rc"
