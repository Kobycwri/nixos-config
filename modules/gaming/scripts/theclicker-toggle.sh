#!/bin/sh
set -eu

# Start or stop theclicker for this mouse. Launched from the app launcher
# (modules/gaming/autoclicker.nix), so it reports state with notify-send; the udev
# rules that grant access to the mouse and /dev/uinput are in
# modules/gaming/autoclicker.nix.

# A second press (or a double-click on the launcher entry) must not run the
# start branch twice: both would spawn a theclicker, and the pattern below could
# only ever find one of them, leaving the other unkillable from here. The lock
# is released when this script exits, so a later press still toggles.
#
# The lock lives in the session runtime directory, like gsr-common.sh's socket:
# a fixed path in /tmp would be shared with every other account on the machine,
# which is exactly the case a fallback would be used in. The launcher only runs
# inside the session, where the variable exists, so refusing is safe.
if [ -z "${XDG_RUNTIME_DIR:-}" ]; then
	printf 'theclicker: XDG_RUNTIME_DIR is unset; run this from the Hyprland session\n' >&2
	exit 1
fi
exec 9>"$XDG_RUNTIME_DIR/theclicker.lock" || exit 1
flock -n 9 || exit 0

# Use the stable by-id path here, NOT /dev/input/event13
DEVICE="/dev/input/by-id/usb-18f8_USB_GAMING_MOUSE-event-mouse"
# Match the stable part of the path, not the exact device name: by-id appends a
# suffix when the mouse re-enumerates, so a running instance started with the
# old name would otherwise be invisible to this script and impossible to stop.
PATTERN="theclicker run -d /dev/input/by-id/usb-18f8_USB_GAMING_MOUSE"

if pgrep -f "$PATTERN" >/dev/null 2>&1; then
	pkill -f "$PATTERN" || true
	notify-send "Autoclicker" "Stopped" 2>/dev/null || true
	exit 0
fi

# fd 9 is the lock, and theclicker must not inherit it: it would hold the lock
# for as long as it runs, so the next press could never stop it.
setsid theclicker run -d "$DEVICE" -c10 -C0 -l276 -H --grab \
	>/dev/null 2>&1 9>&- &

# setsid may fork, so poll instead of trusting $!: report "Started" only once
# the process is actually there, and fail loudly when the device is missing.
for _ in 1 2 3 4 5 6 7 8 9 10; do
	if pgrep -f "$PATTERN" >/dev/null 2>&1; then
		notify-send "Autoclicker" "Started — hold side button to click" 2>/dev/null || true
		exit 0
	fi
	sleep 0.2
done

echo "theclicker: failed to start (is the mouse connected?)" >&2
notify-send -u critical "Autoclicker" "Failed to start — is the mouse connected?" 2>/dev/null || true
exit 1
