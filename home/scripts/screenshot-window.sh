#!/bin/sh
# Capture the focused window with grimblast, save it and copy it.
# Bound to SUPER+Print in home/programs/hyprland.lua.
#
# grimblast writes straight to the path it is given and creates the file before
# grabbing, so closing the window mid-capture leaves a truncated PNG behind.
# png_complete rejects that rather than reporting a broken image as saved.
# grimblast copysave is not used: it runs wl-copy before the file can be
# checked, so a failed grab puts an empty 0-byte image/png on the clipboard.
# `grimblast save` only writes the file; the image is copied here after it
# passes png_complete, so a failed capture leaves the clipboard cleared.
# The path grimblast prints is dropped. mktemp also keeps the name unique when
# two shots fire in the same second. Both outcomes are reported with
# notify-send, otherwise a keybind gives no feedback at all. The old clipboard is
# cleared before the capture starts so a quick paste while grimblast is busy
# cannot send the previous screenshot.
script_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd) || exit 1
# shellcheck source=home/scripts/screenshot-common.sh
. "$script_dir/screenshot-common.sh"

mkdir -p "$screenshot_dir" || exit 1
file=$(mktemp "$screenshot_dir/$(date +%Y-%m-%d-%H%M%S)-XXXX.png") || exit 1
trap 'rm -f "$file"' EXIT

screenshot_clear_clipboard

rc=0
grimblast save active "$file" >/dev/null || rc=$?

if [ "$rc" -ne 0 ] || ! png_complete "$file"; then
	screenshot_failed "grimblast produced no image (no focused window?)"
	exit 1
fi
trap - EXIT

rc=0
wl-copy -t image/png <"$file" || rc=$?
screenshot_saved "$file" "$rc"
