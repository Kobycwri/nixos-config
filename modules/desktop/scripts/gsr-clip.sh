#!/bin/sh
# Save the last gsr_clip_seconds of the replay buffer. Bound to SUPER+F10 in
# modules/desktop/hyprland.lua; SUPER+F9 (gsr-toggle.sh) starts the buffer.
# Settings live in gsr-common.sh.
#
# gsr-cli waits for the save to finish and prints the path it wrote, so the
# notification names the file that is on disk rather than the one requested.
# That wait is the reason the keybind can be pressed repeatedly: each save is
# complete by the time this script returns. The notification's "Play in mpv"
# action starts mpv on the saved file.
set -eu

script_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd) || exit 1
# shellcheck source=modules/desktop/scripts/gsr-common.sh
. "$script_dir/gsr-common.sh"

if ! gsr_running; then
	# F9 pressed just before this may have stopped the buffer: gsr-cli returns
	# before the recorder has exited, so the socket still answers for a moment.
	# One retry saves the clip instead of reporting a recorder that is still
	# shutting down, and a press on a genuinely stopped buffer is only delayed
	# by the sleep below.
	sleep 1
	if ! gsr_running; then
		gsr_notify -u critical "Clip not saved" "Replay buffer is not running — press SUPER+F9 first"
		exit 1
	fi
fi

# stderr is captured too, so a refusal says what went wrong instead of
# repeating the generic message. Saving early is not a refusal: gsr writes the
# shorter clip it has buffered so far.
if ! out=$(gsr-cli -ipc "$gsr_socket" save-replay "$gsr_clip_seconds" 2>&1); then
	gsr_notify -u critical "Clip not saved" "Could not save the clip${out:+: $out}"
	exit 1
fi

# -A implies --wait, so notify-send stays until the notification closes and
# prints the chosen action key (empty when dismissed). A notification server
# without action support, or a failed notify-send, is non-fatal: the clip is
# already on disk.
action=$(notify-send -a "Screen Recorder" -i video-x-generic \
	-A "play=Play in mpv" \
	"Clip saved" "$(basename -- "$out") — last ${gsr_clip_seconds}s" 2>/dev/null) || action=""
if [ "$action" = "play" ]; then
	setsid mpv "$out" >/dev/null 2>&1 &
fi
