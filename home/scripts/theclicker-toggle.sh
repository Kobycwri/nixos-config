#!/usr/bin/env bash
set -euo pipefail

# Start or stop theclicker for this mouse. Launched from the app launcher
# (home/programs/default.nix), so it reports state with notify-send; the udev
# rules that grant access to the mouse and /dev/uinput are in
# modules/gaming/autoclicker.nix.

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

setsid theclicker run -d "$DEVICE" -c10 -C0 -l276 -H --grab \
    >/dev/null 2>&1 &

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
