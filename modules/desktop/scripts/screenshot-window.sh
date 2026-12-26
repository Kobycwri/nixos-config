#!/bin/sh
# Capture the focused window, save it to ~/Pictures/Screenshots and copy it.
# Bound to SUPER+Print in modules/desktop/hyprland.lua.
#
# `grimblast save` writes the file without touching the clipboard; the PNG is
# checked and copied here. grimblast copysave would copy before the check, so a
# failed grab would leave an empty image/png on the clipboard.
script_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd) || exit 1
# shellcheck source=modules/desktop/scripts/screenshot-common.sh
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
