#!/bin/sh
# Shared by screenshot-full.sh, screenshot-region.sh and screenshot-window.sh.
# Sourced, not run: the save/copy/notify path is the same for all three, so one
# copy keeps their messages and failure handling from drifting apart.

# Read by the scripts that source this file, so shellcheck cannot see the use
# when it lints this file on its own.
# shellcheck disable=SC2034
screenshot_dir="$HOME/Pictures/Screenshots"

# A file that stops before the PNG IEND chunk is not an image. grim and
# grimblast both create the file before writing pixels, and a window closing
# mid-capture leaves a truncated PNG behind, so checking only -s would report
# that as a saved screenshot.
png_complete() {
	[ "$(od -An -tx1 -N8 "$1" 2>/dev/null | tr -d ' \n')" = "89504e470d0a1a0a" ] &&
		[ "$(tail -c 8 "$1" 2>/dev/null | od -An -tx1 | tr -d ' \n')" = "49454e44ae426082" ]
}

# Drop the old clipboard contents once a capture has started. grim's encode and
# wl-copy's temp-file write can take a while under load, so without this a
# quick paste sends the previous screenshot. A failed clear is non-fatal: the
# final wl-copy still replaces the clipboard or reports the failure there.
screenshot_clear_clipboard() {
	wl-copy --clear >/dev/null 2>&1 || true
}

# notify-send is non-fatal everywhere: the file is already saved by the time a
# notification is attempted.
screenshot_failed() {
	printf 'screenshot: %s\n' "$1" >&2
	notify-send -a Screenshot -u critical "Screenshot failed" "$1" 2>/dev/null || true
}

# $2 is the wl-copy/grimblast status: 0 when the image also reached the
# clipboard.
screenshot_saved() {
	if [ "$2" -eq 0 ]; then
		note="$(basename "$1") — copied to clipboard"
	else
		printf 'screenshot: %s saved, copying to the clipboard failed\n' "$1" >&2
		note="$(basename "$1") — clipboard copy failed"
	fi
	notify-send -a Screenshot -i "$1" "Screenshot saved" "$note" 2>/dev/null || true
}
