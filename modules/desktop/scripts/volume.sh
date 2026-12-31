#!/usr/bin/env bash
# Volume keys: change the default sink (`up`, `down`, `mute`) or the default
# microphone (`mic-up`, `mic-down`, `mic-mute`) and show a small mako OSD
# (progress bar through the freedesktop `value` hint). This replaces swayosd,
# whose GTK4 server held about 180 MB RSS.
set -euo pipefail

case ${1:-} in
up | down | mute)
	target=@DEFAULT_AUDIO_SINK@
	label=Volume
	action=$1
	;;
mic-up | mic-down | mic-mute)
	target=@DEFAULT_AUDIO_SOURCE@
	label=Mic
	action=${1#mic-}
	;;
*)
	echo "usage: $0 up|down|mute|mic-up|mic-down|mic-mute" >&2
	exit 2
	;;
esac

case $action in
up) wpctl set-volume "$target" 5%+ ;;
down) wpctl set-volume "$target" 5%- ;;
mute) wpctl set-mute "$target" toggle ;;
esac

state=$(wpctl get-volume "$target")
muted=0
case $state in *MUTED*) muted=1 ;; esac
level=${state#Volume: }
level=${level%% *}
percent=$(awk -v v="$level" 'BEGIN { printf "%d", v * 100 + 0.5 }')

if ((muted)); then
	if [[ $label == Mic ]]; then
		summary="Mic muted"
	else
		summary="Muted"
	fi
	value=0
else
	summary="${label} ${percent}%"
	value=$percent
fi
((value > 100)) && value=100

id_file="${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}/osd.notification-id"
args=(-a OSD -p -t 1200 -h "int:value:$value")
last_id=''
if [[ -r $id_file ]]; then
	read -r last_id <"$id_file" || last_id=''
fi
if [[ $last_id =~ ^[1-9][0-9]*$ ]]; then
	args+=(-r "$last_id")
fi
id=$(notify-send "${args[@]}" "$summary" 2>/dev/null || true)
if [[ $id =~ ^[0-9]+$ ]]; then
	printf '%s\n' "$id" >"$id_file" 2>/dev/null || true
fi
