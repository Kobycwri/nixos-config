#!/usr/bin/env bash
# Follows MPD's MPRIS player for the now-playing.service user unit
# (modules/desktop/session.nix): sends the top-centre song-change toast,
# writes the side-peek state and the Waybar custom/mpris JSON, and signals
# Waybar when the status or metadata changes.
set -euo pipefail

sep=$'\x1f'
runtime=${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}
id_file="$runtime/now-playing.notification-id"
state_dir="$runtime/now-playing"
bar_file="$state_dir/bar.json"
script_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
fallback=$script_dir/music-note.png
mkdir -p -- "$state_dir"
last=

json_escape() {
	local value=$1
	value=${value//\\/\\\\}
	value=${value//\"/\\\"}
	value=${value//$'\n'/\\n}
	value=${value//$'\r'/\\r}
	value=${value//$'\t'/\\t}
	printf '%s' "$value"
}

clip() {
	local text=$1 max=${2:-40}
	# Bash only counts and slices characters in a UTF-8 locale; the service can
	# inherit LC_ALL=C, where slicing by bytes would cut a character in half.
	local LC_ALL=C.UTF-8
	if ((${#text} <= max)); then
		printf '%s' "$text"
		return
	fi
	printf '%s…' "${text:0:max-1}"
}

signal_bar() {
	# NixOS wraps Waybar, so its process name is .waybar-wrapped (15 chars).
	pkill -RTMIN+8 -x .waybar-wrapped >/dev/null 2>&1 ||
		pkill -RTMIN+8 -x waybar >/dev/null 2>&1 || true
}

format_time() {
	local total=$1
	if ((total >= 3600)); then
		printf '%d:%02d:%02d' "$((total / 3600))" "$(((total % 3600) / 60))" "$((total % 60))"
	else
		printf '%d:%02d' "$((total / 60))" "$((total % 60))"
	fi
}

join_meta() {
	local joined='' part
	for part in "$@"; do
		[[ -n $part ]] || continue
		if [[ -n $joined ]]; then
			joined+=" - "
		fi
		joined+=$part
	done
	printf '%s' "$joined"
}

art_path() {
	local arturl=$1 art=''
	if [[ -n $arturl ]]; then
		art=${arturl#file://}
		art=${art//%20/ }
	fi
	printf '%s' "$art"
}

write_bar() {
	local status=$1 artist=$2 album=$3 title=$4 length=$5 position=$6
	local text='' class='' tooltip='' meta='' prefix='' time_part=''
	local len_s=0 pos_s=0 state=Playing joined=''
	if [[ $status == Playing || $status == Paused ]]; then
		meta=$(join_meta "$title" "$artist" "$album")
		meta=$(clip "$meta" 40)
		if [[ $status == Paused ]]; then
			prefix=' '
			class=paused
		else
			prefix=' '
		fi
		if [[ $length =~ ^[0-9]+$ ]] && ((length > 0)); then
			len_s=$(((length + 500000) / 1000000))
			pos_s=${position%%.*}
			[[ $pos_s =~ ^[0-9]+$ ]] || pos_s=0
			if ((pos_s > len_s)); then
				pos_s=$len_s
			fi
			time_part="[$(format_time "$pos_s")/$(format_time "$len_s")]"
		fi
		if [[ -n $meta && -n $time_part ]]; then
			text="$prefix$meta $time_part"
		elif [[ -n $meta ]]; then
			text="$prefix$meta"
		elif [[ -n $time_part ]]; then
			text="$prefix$time_part"
		fi
		local -a tooltip_lines=()
		[[ -n $title ]] && tooltip_lines+=("$title")
		joined=$(join_meta "$artist" "$album")
		[[ -n $joined ]] && tooltip_lines+=("$joined")
		[[ $status == Paused ]] && state=Paused
		if ((len_s > 0)); then
			tooltip_lines+=("$state $(format_time "$pos_s") / $(format_time "$len_s")")
		else
			tooltip_lines+=("$state")
		fi
		tooltip=$(printf '%s\n' "${tooltip_lines[@]}")
	fi
	local json
	json=$(printf '{"text":"%s","class":"%s","tooltip":"%s"}' \
		"$(json_escape "$text")" "$class" "$(json_escape "$tooltip")")
	printf '%s\n' "$json" >"$bar_file.tmp"
	mv -f -- "$bar_file.tmp" "$bar_file"
	signal_bar
}

write_state() {
	local status=$1 artist=$2 album=$3 title=$4 arturl=$5 length=$6 position=$7
	local art
	art=$(art_path "$arturl")
	printf '%s\n' "$status" >"$state_dir/status"
	printf '%s\n' "$artist" >"$state_dir/artist"
	printf '%s\n' "$album" >"$state_dir/album"
	printf '%s\n' "$title" >"$state_dir/title"
	if [[ -n $art ]]; then
		printf '%s\n' "$art" >"$state_dir/art"
	else
		rm -f -- "$state_dir/art"
	fi
	write_bar "$status" "$artist" "$album" "$title" "$length" "$position"
}

notify() {
	local artist=$1 album=$2 title=$3 arturl=$4
	local summary body=''
	summary=$(clip "${title:-${artist:-$album}}" 42)
	if [[ -n $title ]]; then
		if [[ -n $artist && -n $album ]]; then
			body="$artist — $album"
		elif [[ -n $artist ]]; then
			body=$artist
		elif [[ -n $album ]]; then
			body=$album
		fi
	fi
	body=$(clip "$body" 24)
	local art cover=$fallback
	art=$(art_path "$arturl")
	if [[ -n $art && -f $art ]]; then
		cover=$art
	fi
	local args=(-a "Now playing" -p -t 3000 -i "$cover")
	local last_id=''
	if [[ -r $id_file ]]; then
		read -r last_id <"$id_file" || last_id=''
	fi
	if [[ $last_id =~ ^[1-9][0-9]*$ ]]; then
		args+=(-r "$last_id")
	fi
	local id
	id=$(notify-send "${args[@]}" "$summary" "$body" 2>/dev/null || true)
	if [[ $id =~ ^[0-9]+$ ]]; then
		printf '%s\n' "$id" >"$id_file" 2>/dev/null || true
	fi
}

format="{{status}}${sep}{{artist}}${sep}{{album}}${sep}{{title}}${sep}{{mpris:trackid}}${sep}{{mpris:artUrl}}${sep}{{mpris:length}}"
# A stopped mpd-mpris exits the follow; the service restarts it after 2 s.
while IFS=$sep read -r status artist album title trackid arturl length; do
	# A stop clears the memory and the state so replaying the same track
	# notifies again and the bar/card do not show stale metadata.
	if [[ $status == Stopped ]]; then
		last=''
		write_state Stopped '' '' '' '' '' ''
		continue
	fi
	position=''
	if [[ $status == Playing || $status == Paused ]]; then
		position=$(playerctl --player=mpd position 2>/dev/null || true)
	fi
	write_state "$status" "$artist" "$album" "$title" "$arturl" "$length" "$position"
	[[ $status == Playing ]] || continue
	[[ -n $title || -n $artist || -n $album ]] || continue
	key="$trackid"$'\x1f'"$artist"$'\x1f'"$album"$'\x1f'"$title"
	if [[ $key == "$last" ]]; then
		continue
	fi
	last=$key
	notify "$artist" "$album" "$title" "$arturl"
done < <(playerctl --player=mpd --follow metadata --format "$format" 2>/dev/null || true)
