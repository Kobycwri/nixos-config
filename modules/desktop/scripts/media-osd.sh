#!/usr/bin/env bash
# Media keys and remaining-time OSD. With an action it runs playerctl first, so
# a play/pause or skip shows the new remaining time; with no action (SUPER+I) it
# only shows the time left in the active song or video. The small mako OSD uses
# the shared OSD app name and notification slot.
set -euo pipefail

id_file="${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}/osd.notification-id"
sep=$'\x1f'

show_osd() {
	local summary=$1 value=${2:-} body=${3:-} id='' last_id=''
	local args=(-a OSD -p -t 1200)
	if [[ -n $value ]]; then
		args+=(-h "int:value:$value")
	fi
	if [[ -r $id_file ]]; then
		read -r last_id <"$id_file" || last_id=
	fi
	if [[ $last_id =~ ^[1-9][0-9]*$ ]]; then
		args+=(-r "$last_id")
	fi
	id=$(notify-send "${args[@]}" "$summary" "$body" 2>/dev/null || true)
	if [[ $id =~ ^[0-9]+$ ]]; then
		printf '%s\n' "$id" >"$id_file" 2>/dev/null || true
	fi
}

format_time() {
	local seconds=$1 hours minutes rest
	((seconds < 0)) && seconds=0
	hours=$((seconds / 3600))
	minutes=$((seconds % 3600 / 60))
	rest=$((seconds % 60))
	if ((hours > 0)); then
		printf '%d:%02d:%02d' "$hours" "$minutes" "$rest"
	else
		printf '%d:%02d' "$minutes" "$rest"
	fi
}

case ${1:-} in
"") action='' ;;
play-pause | next | previous | stop) action=$1 ;;
*)
	echo "usage: $0 [play-pause|next|previous|stop]" >&2
	exit 2
	;;
esac

if [[ -n $action ]]; then
	playerctl "$action" >/dev/null 2>&1 || true
fi
# Stopping clears the bar; there is no time left to show.
[[ $action == stop ]] && exit 0

metadata=$(playerctl --player=playerctld metadata --format "{{status}}${sep}{{mpris:length}}${sep}{{title}}" 2>/dev/null || true)
IFS=$sep read -r status length title <<<"$metadata" || true
if [[ -z $status || $status == Stopped || ! $length =~ ^[0-9]+$ ]] || ((length == 0)); then
	show_osd "Nothing playing"
	exit 0
fi

position=$(playerctl --player=playerctld position 2>/dev/null || true)
if [[ ! $position =~ ^[0-9]+([.][0-9]+)?$ ]]; then
	position=0
fi

remaining=$(awk -v len="$length" -v pos="$position" 'BEGIN {
	r = len / 1000000 - pos;
	if (r < 0) r = 0;
	printf "%d", r + 0.5;
}')
progress=$(awk -v len="$length" -v pos="$position" 'BEGIN {
	p = len > 0 ? pos * 100 / (len / 1000000) : 0;
	if (p < 0) p = 0;
	if (p > 100) p = 100;
	printf "%d", p + 0.5;
}')

show_osd "$(format_time "$remaining") left" "$progress" "$title"
