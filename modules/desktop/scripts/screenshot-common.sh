#!/bin/sh
# Shared by screenshot-full.sh, screenshot-region.sh and screenshot-window.sh.
# Sourced, not run.

# shellcheck disable=SC2034
screenshot_dir="$HOME/Pictures/Screenshots"

# A save is complete only with the PNG signature at the start and the IEND
# chunk at the end: grim and grimblast create the file before writing pixels,
# so a failed capture can leave an empty or truncated PNG behind.
png_complete() {
	[ "$(od -An -tx1 -N8 "$1" 2>/dev/null | tr -d ' \n')" = "89504e470d0a1a0a" ] &&
		[ "$(tail -c 8 "$1" 2>/dev/null | od -An -tx1 | tr -d ' \n')" = "49454e44ae426082" ]
}

# Replace the clipboard with empty text when a capture starts, so a quick paste
# cannot send the previous screenshot. wl-copy --clear is not used: it sets a
# null selection, and Noctalia's clipboard service treats that as its source
# closing and restores the previous clipboard from its backup. A live
# empty-text selection offers no image and is never restored. A failed clear is
# non-fatal: the final wl-copy replaces the clipboard or reports the failure.
screenshot_clear_clipboard() {
	printf '' | wl-copy -t text/plain >/dev/null 2>&1 || true
}

# notify-send is non-fatal everywhere: the file is already saved.
screenshot_failed() {
	printf 'screenshot: %s\n' "$1" >&2
	notify-send -a Screenshot -u critical "Screenshot failed" "$1" 2>/dev/null || true
}

# $2 is the wl-copy status: 0 when the image also reached the clipboard.
screenshot_saved() {
	if [ "$2" -eq 0 ]; then
		note="$(basename "$1") — copied to clipboard"
	else
		printf 'screenshot: %s saved, copying to the clipboard failed\n' "$1" >&2
		note="$(basename "$1") — clipboard copy failed"
	fi
	notify-send -a Screenshot -i "$1" "Screenshot saved" "$note" 2>/dev/null || true
}
