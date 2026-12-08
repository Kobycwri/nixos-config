#!/usr/bin/env bash
set -euo pipefail

# Use the stable by-id path here, NOT /dev/input/event13
DEVICE="/dev/input/by-id/usb-18f8_USB_GAMING_MOUSE-event-mouse"
PATTERN="theclicker run -d $DEVICE"

if pgrep -f "$PATTERN" >/dev/null 2>&1; then
    pkill -f "$PATTERN" || true
    notify-send "Autoclicker" "Stopped" 2>/dev/null || true
else
    setsid theclicker run -d "$DEVICE" -c10 -C0 -l276 -H --grab \
        >/dev/null 2>&1 &
    notify-send "Autoclicker" "Started — hold side button to click" 2>/dev/null || true
fi
