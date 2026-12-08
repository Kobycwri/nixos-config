#!/bin/sh
# Capture the focused window with grimblast, save it and copy it.
# Bound to SUPER+Print in home/programs/extra/hyprland.lua.
#
# grimblast writes straight to the path it is given, so it gets the mktemp name
# and the window is only kept once an image is actually there; with no focused
# window it fails, and that must not leave a broken PNG or a cleared clipboard.
# The path grimblast prints is dropped. mktemp also keeps the name unique when
# two shots fire in the same second.
DIR="$HOME/Pictures/Screenshots"

mkdir -p "$DIR" || exit 1
FILE=$(mktemp "$DIR/$(date +%Y-%m-%d-%H%M%S)-XXXX.png") || exit 1
trap 'rm -f "$FILE"' EXIT

rc=0
grimblast copysave active "$FILE" > /dev/null || rc=$?

if [ ! -s "$FILE" ]; then
	echo "screenshot: grimblast produced no image (no focused window?)" >&2
	exit 1
fi

trap - EXIT
[ "$rc" -eq 0 ] ||
	echo "screenshot: $FILE saved, copying to the clipboard failed" >&2
