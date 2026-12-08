#!/bin/sh
# Capture every output, save it to ~/Pictures/Screenshots and copy it.
# Bound to ALT+Print in home/programs/extra/hyprland.lua.
#
# The file is created by mktemp, so the name is unique even when two shots fire
# in the same second or two scripts run together, and the file is removed again
# if grim fails: a failed capture used to leave an empty PNG behind (the file
# exists before any pixels are written), replace the clipboard with nothing and
# still exit 0.
DIR="$HOME/Pictures/Screenshots"

mkdir -p "$DIR" || exit 1
FILE=$(mktemp "$DIR/$(date +%Y-%m-%d-%H%M%S)-XXXX.png") || exit 1
trap 'rm -f "$FILE"' EXIT

if ! grim - > "$FILE" || [ ! -s "$FILE" ]; then
	echo "screenshot: grim produced no image" >&2
	exit 1
fi

trap - EXIT
wl-copy -t image/png < "$FILE" ||
	echo "screenshot: $FILE saved, copying to the clipboard failed" >&2
