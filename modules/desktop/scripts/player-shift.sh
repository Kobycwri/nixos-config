#!/usr/bin/env bash
# Switch the active player for the plain media keys. Bound to
# SUPER+XF86AudioNext/Prev in modules/desktop/hyprland.lua.
#
# `playerctld shift` does not ask D-Bus to start the daemon, and Hyprland hides
# the command's output, so a dead playerctld or a queue with only one player
# looked the same as a switch that worked. Start the service once and retry
# when the daemon is down, and report the result with notify-send.
#
# Each press replaces the previous toast by reusing its notification ID, so
# repeated presses leave one notification instead of a stack. When MPRIS
# reports `mpris:artUrl`, the icon is the current track's cover or video
# thumbnail; Noctalia reads it from the image-path hint, which keeps the
# artwork untinted (app_icon would be tinted by colorize_icons).
set -euo pipefail

case ${1:-} in
shift | unshift) action=$1 ;;
*)
	echo "usage: $0 shift|unshift" >&2
	exit 2
	;;
esac

id_file="${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}/player-shift.notification-id"

notify() {
	local body=$1 art=${2:-} id='' last_id=''
	local args=(-a "Media keys" -p)
	if [[ -r $id_file ]]; then
		read -r last_id <"$id_file" || last_id=
	fi
	if [[ $last_id =~ ^[1-9][0-9]*$ ]]; then
		args+=(-r "$last_id")
	fi
	if [[ -n $art ]]; then
		args+=(-h "string:image-path:$art")
	fi
	id=$(notify-send "${args[@]}" "Media player" "$body" 2>/dev/null || true)
	if [[ $id =~ ^[0-9]+$ ]]; then
		printf '%s\n' "$id" >"$id_file" 2>/dev/null || true
	fi
}

art_for() {
	playerctl -p "$1" metadata mpris:artUrl 2>/dev/null || true
}

# playerctl -l also lists playerctld itself, so count only real players and read
# the active name from playerctld after a shift.
real_players() {
	playerctl -l 2>/dev/null | grep -vx playerctld || true
}

active_player() {
	playerctl --player=playerctld metadata --format '{{playerName}}' 2>/dev/null || true
}

mapfile -t players < <(real_players)
if ((${#players[@]} == 0)); then
	notify "No media players are running"
	exit 0
fi
if ((${#players[@]} == 1)); then
	notify "Only one player: ${players[0]}" "$(art_for "${players[0]}")"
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

active=$(active_player)
mapfile -t players < <(real_players)
if ((${#players[@]} == 0)); then
	notify "No media players are running"
else
	if [[ -z $active ]]; then
		active=${players[0]}
	fi
	notify "Now controlling ${active} (${#players[@]} players)" "$(art_for "$active")"
fi
