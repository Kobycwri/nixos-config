#!/bin/sh
# Start or stop the replay buffer. Bound to SUPER+F9 in
# modules/desktop/hyprland.lua; SUPER+F10 (gsr-clip.sh) saves a clip out of
# the running buffer. Settings live in gsr-common.sh.
#
# Stopping goes through gsr-cli instead of a signal or pkill so the instance is
# the only one affected: in replay mode that ends the session without saving a
# file nobody asked for, and a regular recording (started with `gsr-cli
# start-replay-recording`) is saved rather than discarded.
set -eu

script_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd) || exit 1
# shellcheck source=modules/desktop/scripts/gsr-common.sh
. "$script_dir/gsr-common.sh"

# A second press inside the startup poll below would see no socket yet (the
# first recorder has not bound it), unlink the socket that one is about to bind
# and start a second recorder -- two NVENC sessions and doubled audio. The lock
# makes a repeat press a no-op; it is released when this script exits, so a
# later press still toggles normally.
exec 9>"$XDG_RUNTIME_DIR/gsr.lock" || exit 1
flock -n 9 || exit 0

if gsr_running; then
	if ! out=$(gsr-cli -ipc "$gsr_socket" stop 2>&1); then
		gsr_notify -u critical "Replay buffer" "Could not stop: $out"
		exit 1
	fi
	# `stop` returns before the recorder has exited: it finalises the mp4 and
	# removes the socket afterwards, which takes a moment. Pressing F9 again in
	# that window has to start a new buffer, not repeat "Stopped" at a dead
	# socket, so wait for the socket to go away before reporting.
	for _ in 1 2 3 4 5 6 7 8 9 10 11 12 13 14 15 16 17 18 19 20; do
		gsr_running || break
		sleep 0.2
	done
	gsr_notify "Replay buffer" "Stopped"
	exit 0
fi

# Catch a renamed or unplugged output here, where the message can name what is
# connected, instead of leaving the recorder to fail on it.
gsr_check_monitor || exit 1

# A socket left behind by an instance that was killed cannot be bound again, and
# gsr-cli would report a dead recorder as running.
rm -f "$gsr_socket"

if ! mkdir -p "$gsr_dir"; then
	gsr_notify -u critical "Replay buffer" "Cannot create $gsr_dir"
	exit 1
fi

# The recorder outlives the keybind that ran it, so it is detached with setsid
# and its output goes to a log instead of a terminal that does not exist. The
# last line of that log is what a failed start reports.
log="$XDG_RUNTIME_DIR/gsr.log"

# gsr_opts is a list of flags to expand, not a single argument. The audio
# source has spaces in the application name, so it stays quoted as its own
# argument. fd 9 is the lock, and the recorder must not inherit it: it would
# hold the lock for as long as it runs, turning every later press into a no-op.
# shellcheck disable=SC2086
setsid gpu-screen-recorder $gsr_opts -a "$gsr_audio" -o "$gsr_dir" -ipc "$gsr_socket" >"$log" 2>&1 9>&- &

# setsid may fork, so poll for the socket rather than trusting $!: the recorder
# is only "started" once it is capturing, and a driver or device error shows up
# as a socket that never appears.
i=0
while [ "$i" -lt 50 ]; do
	if gsr_running; then
		gsr_notify "Replay buffer" "Running — SUPER+F10 saves the last ${gsr_clip_seconds}s"
		exit 0
	fi
	i=$((i + 1))
	sleep 0.1
done

# A recorder that died before writing a line leaves no reason, so the message
# points at the log instead of defaulting to an empty "Failed to start: ".
reason=$(tail -n 1 "$log" 2>/dev/null) || reason=""
gsr_notify -u critical "Replay buffer" "Failed to start${reason:+: $reason} (log: $log)"
exit 1
