#!/bin/sh
# Capture every output, save it to ~/Pictures/Screenshots and copy it.
# Bound to ALT+Print in home/programs/extra/hyprland.lua.
#
# The file is created by mktemp, so the name is unique even when two shots fire
# in the same second or two scripts run together, and the file is removed again
# if grim fails: a failed capture used to leave an empty PNG behind (the file
# exists before any pixels are written), replace the clipboard with nothing and
# still exit 0. Both outcomes are reported with notify-send, otherwise a keybind
# gives no feedback at all. notify-send is non-fatal: the image is already saved.
DIR="$HOME/Pictures/Screenshots"

mkdir -p "$DIR" || exit 1
FILE=$(mktemp "$DIR/$(date +%Y-%m-%d-%H%M%S)-XXXX.png") || exit 1
trap 'rm -f "$FILE"' EXIT

if ! grim - > "$FILE" || [ ! -s "$FILE" ]; then
	echo "screenshot: grim produced no image" >&2
	notify-send -a Screenshot -u critical "Screenshot failed" "grim produced no image" 2>/dev/null || true
	exit 1
fi

trap - EXIT

if wl-copy -t image/png < "$FILE"; then
	NOTE="$(basename "$FILE") — copied to clipboard"
else
	echo "screenshot: $FILE saved, copying to the clipboard failed" >&2
	NOTE="$(basename "$FILE") — clipboard copy failed"
fi

notify-send -a Screenshot -i "$FILE" "Screenshot saved" "$NOTE" 2>/dev/null || true
