#!/bin/sh
# Capture every output, save it to ~/Pictures/Screenshots and copy it.
# Bound to ALT+Print in home/programs/hyprland.lua.
#
# The file is created by mktemp, so the name is unique even when two shots fire
# in the same second or two scripts run together. grim creates the file before
# writing pixels, so a failed capture would otherwise leave an empty or
# truncated PNG behind, replace the clipboard with nothing and still exit 0;
# the shared png_complete check removes it and reports the failure instead. The
# old clipboard is cleared before the capture starts so a quick paste while grim
# or wl-copy is busy cannot send the previous screenshot.
script_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd) || exit 1
# shellcheck source=home/scripts/screenshot-common.sh
. "$script_dir/screenshot-common.sh"

mkdir -p "$screenshot_dir" || exit 1
file=$(mktemp "$screenshot_dir/$(date +%Y-%m-%d-%H%M%S)-XXXX.png") || exit 1
trap 'rm -f "$file"' EXIT

screenshot_clear_clipboard

if ! grim - >"$file" || ! png_complete "$file"; then
	screenshot_failed "grim produced no image"
	exit 1
fi
trap - EXIT

rc=0
wl-copy -t image/png <"$file" || rc=$?

screenshot_saved "$file" "$rc"
