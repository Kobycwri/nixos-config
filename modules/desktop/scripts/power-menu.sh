#!/usr/bin/env bash
# Session menu (SUPER+S): lock the screen, suspend, log out, reboot or power off.
set -euo pipefail

choice=$(
	printf '%s\n' "Lock screen" "Suspend" "Log out" "Reboot" "Power off" |
		fuzzel --dmenu --no-sort --prompt "Session " --placeholder "Session action"
) || exit 0
case $choice in
"Lock screen")
	if ! pidof hyprlock >/dev/null 2>&1; then
		exec hyprlock --grace 3
	fi
	;;
Suspend) exec systemctl suspend ;;
"Log out") exec hyprctl dispatch exit ;;
Reboot) exec systemctl reboot ;;
"Power off") exec systemctl poweroff ;;
esac
