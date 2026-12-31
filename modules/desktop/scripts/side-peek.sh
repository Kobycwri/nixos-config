#!/usr/bin/env bash
# Show or dismiss the right-edge hover card (a mako notification) with the
# current MPD cover, title and artist. side-peek.service runs `show` when the
# pointer enters its edge strip and `hide` when the pointer leaves.
set -euo pipefail

runtime=${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}
state_dir=$runtime/now-playing
id_file=$runtime/side-peek.id
script_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
fallback=$script_dir/music-note.png

read_line() {
	local file=$1 value=''
	if [[ -r $file ]]; then
		IFS= read -r value <"$file" || value=''
	fi
	printf '%s' "$value"
}

hide_card() {
	local id=''
	if [[ -r $id_file ]]; then
		IFS= read -r id <"$id_file" || id=''
		if [[ $id =~ ^[1-9][0-9]*$ ]]; then
			makoctl dismiss -h -n "$id" 2>/dev/null || true
		fi
		rm -f -- "$id_file"
	fi
}

show_card() {
	local cover=$fallback art title artist status summary body id=''
	art=$(read_line "$state_dir/art")
	if [[ -n $art && -f $art ]]; then
		cover=$art
	fi
	title=$(read_line "$state_dir/title")
	artist=$(read_line "$state_dir/artist")
	status=$(read_line "$state_dir/status")
	if [[ $status == Stopped ]]; then
		summary='Nothing playing'
		body=''
	elif [[ -n $title ]]; then
		summary=$title
		body=$artist
	elif [[ -n $artist ]]; then
		summary=$artist
		body=''
	else
		summary='Nothing playing'
		body=''
	fi
	hide_card
	id=$(notify-send -a Peek -p -i "$cover" "$summary" "$body" 2>/dev/null || true)
	if [[ $id =~ ^[0-9]+$ ]]; then
		printf '%s\n' "$id" >"$id_file"
	fi
}

case ${1:-} in
show) show_card ;;
hide) hide_card ;;
*)
	echo "usage: $0 show|hide" >&2
	exit 2
	;;
esac
