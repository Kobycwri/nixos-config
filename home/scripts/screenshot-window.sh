#!/bin/sh
# Capture the focused window with grimblast, save it and copy it.
# Bound to SUPER+Print in home/programs/extra/hyprland.lua.
#
# grimblast writes straight to the path it is given and creates the file before
# grabbing, so closing the window mid-capture leaves a truncated PNG behind.
# png_complete rejects that rather than reporting a broken image as saved.
# The path grimblast prints is dropped. mktemp also keeps the name unique when
# two shots fire in the same second. Both outcomes are reported with
# notify-send, otherwise a keybind gives no feedback at all.
script_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd) || exit 1
# shellcheck source=home/scripts/screenshot-common.sh
. "$script_dir/screenshot-common.sh"

mkdir -p "$screenshot_dir" || exit 1
file=$(mktemp "$screenshot_dir/$(date +%Y-%m-%d-%H%M%S)-XXXX.png") || exit 1
trap 'rm -f "$file"' EXIT

rc=0
grimblast copysave active "$file" > /dev/null || rc=$?

if ! png_complete "$file"; then
	screenshot_failed "grimblast produced no image (no focused window?)"
	exit 1
fi
trap - EXIT

screenshot_saved "$file" "$rc"
