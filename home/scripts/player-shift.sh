#!/usr/bin/env bash
# Switch the active player for the plain media keys. Bound to
# SUPER+XF86AudioNext/Prev in home/programs/hyprland.lua.
#
# `playerctld shift` does not ask D-Bus to start the daemon, and Hyprland hides
# the command's output, so a dead playerctld or a queue with only one player
# looked the same as a switch that worked. Start the service once and retry
# when the daemon is down, and report the result with notify-send.
set -euo pipefail

case ${1:-} in
shift | unshift) action=$1 ;;
*)
	echo "usage: $0 shift|unshift" >&2
	exit 2
	;;
esac

notify() {
	notify-send -a "Media keys" "Media player" "$1" >/dev/null 2>&1 || true
}

mapfile -t players < <(playerctl -l 2>/dev/null || true)
if ((${#players[@]} == 0)); then
	notify "No media players are running"
	exit 0
fi
if ((${#players[@]} == 1)); then
	notify "Only one player: ${players[0]}"
	exit 0
fi

if ! err=$(playerctld "$action" 2>&1); then
	systemctl --user start playerctld.service >/dev/null 2>&1 || true
	if ! err=$(playerctld "$action" 2>&1); then
		echo "player-shift: ${err:-playerctld $action failed}" >&2
		notify "Could not switch player: ${err:-playerctld failed}"
		exit 1
	fi
fi

mapfile -t players < <(playerctl -l 2>/dev/null || true)
if ((${#players[@]} == 0)); then
	notify "No media players are running"
else
	notify "Now controlling ${players[0]} (${#players[@]} players)"
fi
