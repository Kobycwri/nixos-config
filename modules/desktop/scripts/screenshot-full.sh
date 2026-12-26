#!/bin/sh
# Capture every output, save it to ~/Pictures/Screenshots and copy it.
# Bound to ALT+Print in modules/desktop/hyprland.lua.
#
# mktemp keeps the name unique when two shots fire in the same second. The
# clipboard is cleared before grim starts; a failed or incomplete PNG is
# removed and reported instead of copied.
script_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd) || exit 1
# shellcheck source=modules/desktop/scripts/screenshot-common.sh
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
