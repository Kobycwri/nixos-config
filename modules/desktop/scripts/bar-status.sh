#!/usr/bin/env bash
# Waybar custom-module status for the VPN, do-not-disturb, MPD now-playing,
# CPU and RAM modules. The cpu-click and ram-click modes show the detailed
# stats as a notification instead of a hover tooltip. Usage:
# bar-status.sh vpn|dnd|music|cpu|ram|cpu-click|ram-click
set -euo pipefail

PATH="${PATH:-}:/etc/profiles/per-user/$(id -un)/bin:/run/current-system/sw/bin"
export PATH

active_file=${PROTONVPN_ACTIVE:-/run/protonvpn-active}
unit=wg-quick-proton
runtime=${XDG_RUNTIME_DIR:-${TMPDIR:-/tmp}}
cpu_stat_file=${BAR_CPU_STAT:-/proc/stat}
meminfo_file=${BAR_MEMINFO:-/proc/meminfo}
hwmon_dir=${BAR_HWMON_DIR:-/sys/class/hwmon}

vpn_status() {
	if systemctl is-active --quiet "$unit" 2>/dev/null; then
		local profile=''
		if [[ -r $active_file ]]; then
			IFS= read -r profile <"$active_file" || profile=''
		fi
		local label=${profile:-on}
		printf '{"text":"VPN %s","class":"active","tooltip":"Proton VPN: %s"}\n' "$label" "$label"
	else
		printf '{"text":"VPN off","class":"off","tooltip":"Proton VPN: off"}\n'
	fi
}

dnd_status() {
	if makoctl mode 2>/dev/null | grep -qx do-not-disturb; then
		printf '{"text":"󰂛","class":"dnd","tooltip":"Do not disturb: on"}\n'
	else
		printf '{"text":"󰂚","class":"on","tooltip":"Do not disturb: off"}\n'
	fi
}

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
	local LC_ALL=C.UTF-8
	if ((${#text} <= max)); then
		printf '%s' "$text"
		return
	fi
	printf '%s…' "${text:0:max-1}"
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

# Fallback for a missing or empty bar.json: ask MPD directly instead of
# relying on now-playing.service having written the file.
music_direct() {
	local sep=$'\x1f'
	local line status='' artist='' album='' title='' length='' position=''
	line=$(playerctl --player=mpd metadata --format "{{status}}${sep}{{artist}}${sep}{{album}}${sep}{{title}}${sep}{{mpris:length}}" 2>/dev/null) || return 1
	[[ -n $line ]] || return 1
	IFS=$sep read -r status artist album title length <<<"$line"
	if [[ $status != Playing && $status != Paused ]]; then
		printf '{"text":"","class":"","tooltip":""}\n'
		return 0
	fi
	position=$(playerctl --player=mpd position 2>/dev/null || true)
	local meta prefix class='' text='' tooltip='' joined='' time_part=''
	local len_s=0 pos_s=0 state=Playing
	meta=$(join_meta "$title" "$artist" "$album")
	meta=$(clip "$meta" 40)
	if [[ $status == Paused ]]; then
		prefix=' '
		class=paused
		state=Paused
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
	local -a lines=()
	[[ -n $title ]] && lines+=("$title")
	joined=$(join_meta "$artist" "$album")
	[[ -n $joined ]] && lines+=("$joined")
	if ((len_s > 0)); then
		lines+=("$state $(format_time "$pos_s") / $(format_time "$len_s")")
	else
		lines+=("$state")
	fi
	tooltip=$(printf '%s\n' "${lines[@]}")
	printf '{"text":"%s","class":"%s","tooltip":"%s"}\n' \
		"$(json_escape "$text")" "$class" "$(json_escape "$tooltip")"
}

music_status() {
	local file="$runtime/now-playing/bar.json" line=''
	if [[ -r $file ]]; then
		IFS= read -r line <"$file" || true
	fi
	if [[ -n $line && $line != *'"text":""'* ]]; then
		printf '%s\n' "$line"
		return
	fi
	if ! music_direct; then
		printf '{"text":"","class":"","tooltip":""}\n'
	fi
}

cpu_temp() {
	local dir name file value
	for dir in "$hwmon_dir"/hwmon*; do
		[[ -d $dir && -r $dir/name ]] || continue
		IFS= read -r name <"$dir/name" || name=''
		case $name in
		k10temp | zenpower | coretemp | cpu_thermal | soc_thermal) ;;
		*) continue ;;
		esac
		for file in "$dir"/temp*_input; do
			[[ -r $file ]] || continue
			IFS= read -r value <"$file" || continue
			if [[ $value =~ ^-?[0-9]+$ ]] && ((value > -50000 && value < 200000)); then
				printf '%d' $(((value + 500) / 1000))
				return 0
			fi
		done
	done
	return 1
}

# Prints "temp usage vram_used vram_total" from nvidia-smi. Tries each known
# location and skips a failing wrapper; there is no cache because only clicks
# query the GPU. Driver 620 prints a decimal temperature (e.g. 50.57) and can
# mark one field N/A, so each field is parsed on its own.
gpu_stats() {
	local candidate line=''
	local -a candidates=()
	if [[ -n ${NVIDIA_SMI:-} ]]; then
		candidates+=("$NVIDIA_SMI")
	fi
	candidates+=(nvidia-smi /run/current-system/sw/bin/nvidia-smi /run/opengl-driver/bin/nvidia-smi /run/booted-system/sw/bin/nvidia-smi)
	for candidate in "${candidates[@]}"; do
		if [[ $candidate == */* ]]; then
			[[ -x $candidate ]] || continue
		else
			candidate=$(command -v "$candidate" 2>/dev/null) || continue
		fi
		line=$(timeout 2 "$candidate" --query-gpu=temperature.gpu,utilization.gpu,memory.used,memory.total \
			--format=csv,noheader,nounits 2>/dev/null |
			awk -F',' 'NF >= 4 {
				numeric = 0
				for (i = 1; i <= 4; i++) {
					gsub(/[[:space:]]/, "", $i)
					if ($i ~ /^[0-9]+([.][0-9]+)?$/) {
						value[i] = sprintf("%d", int($i + 0.5))
						numeric++
					} else {
						value[i] = "n/a"
					}
				}
				if (numeric > 0) {
					printf "%s %s %s %s\n", value[1], value[2], value[3], value[4]
					exit
				}
			}') || true
		if [[ -n $line ]]; then
			printf '%s\n' "$line"
			return 0
		fi
	done
	return 1
}

cpu_sample() {
	local user nice system idle iowait irq softirq steal total idle_total usage=-1
	local state_file="$runtime/bar-cpu.state" prev_total='' prev_idle=''
	read -r _ user nice system idle iowait irq softirq steal _ <"$cpu_stat_file" || true
	if [[ ${user:-} =~ ^[0-9]+$ && ${idle:-} =~ ^[0-9]+$ ]]; then
		total=$((user + ${nice:-0} + ${system:-0} + idle + ${iowait:-0} + ${irq:-0} + ${softirq:-0} + ${steal:-0}))
		idle_total=$((idle + ${iowait:-0}))
		if [[ -r $state_file ]]; then
			read -r prev_total prev_idle <"$state_file" || true
		fi
		if [[ ${prev_total:-} =~ ^[0-9]+$ && ${prev_idle:-} =~ ^[0-9]+$ ]]; then
			local delta_total=$((total - prev_total)) delta_idle=$((idle_total - prev_idle))
			if ((delta_total > 0 && delta_idle >= 0 && delta_idle <= delta_total)); then
				usage=$(((delta_total - delta_idle) * 100 / delta_total))
			fi
		fi
		if ((usage < 0 && total > 0)); then
			usage=$(((total - idle_total) * 100 / total))
		fi
		((usage >= 0)) || usage=0
		printf '%s %s\n' "$total" "$idle_total" >"$state_file.tmp"
		mv -f -- "$state_file.tmp" "$state_file"
	fi
	((usage >= 0)) || usage=0
	printf '%s' "$usage"
}

cpu_status() {
	local usage
	usage=$(cpu_sample)
	printf '{"text":"CPU %s%%","class":""}\n' "$usage"
}

cpu_click() {
	local usage temp='n/a' summary='' gpu='GPU n/a' gpu_line='' gt='' gu=''
	usage=$(cpu_sample)
	if temp=$(cpu_temp); then
		temp="${temp}°C"
	else
		temp='n/a'
	fi
	summary="CPU ${usage}% · ${temp}"
	if gpu_line=$(gpu_stats); then
		read -r gt gu _ _ <<<"$gpu_line"
		if [[ $gt != n/a && $gu != n/a ]]; then
			gpu="GPU ${gu}% · ${gt}°C"
		elif [[ $gt != n/a ]]; then
			gpu="GPU n/a · ${gt}°C"
		elif [[ $gu != n/a ]]; then
			gpu="GPU ${gu}% · n/a"
		fi
	fi
	notify-send -a System "$summary" "$gpu" >/dev/null 2>&1 || true
}

ram_usage() {
	local key value total=0 avail=0 free=0 buffers=0 cached=0 used=0 percent=0
	if [[ -r $meminfo_file ]]; then
		while read -r key value _; do
			case $key in
			MemTotal:) total=$value ;;
			MemAvailable:) avail=$value ;;
			MemFree:) free=$value ;;
			Buffers:) buffers=$value ;;
			Cached:) cached=$value ;;
			esac
		done <"$meminfo_file"
	fi
	if ((avail <= 0)); then
		avail=$((free + buffers + cached))
	fi
	if ((avail > total)); then
		avail=$total
	fi
	if ((total > 0)); then
		used=$((total - avail))
		percent=$((used * 100 / total))
	fi
	local used_gib total_gib
	used_gib=$(awk -v u="$used" 'BEGIN { printf "%.1f", u / 1048576 }')
	total_gib=$(awk -v t="$total" 'BEGIN { printf "%.1f", t / 1048576 }')
	printf '%s %s %s\n' "$percent" "$used_gib" "$total_gib"
}

ram_status() {
	local percent used_gib total_gib
	read -r percent used_gib total_gib <<<"$(ram_usage)"
	printf '{"text":"RAM %s%%","class":""}\n' "$percent"
}

ram_click() {
	local percent used_gib total_gib summary='' vram='VRAM n/a' gpu_line='' vu='' vt='' vp=0
	read -r percent used_gib total_gib <<<"$(ram_usage)"
	summary="RAM ${used_gib} / ${total_gib} GiB (${percent}%)"
	if gpu_line=$(gpu_stats); then
		read -r _ _ vu vt <<<"$gpu_line"
		if [[ $vu != n/a && $vt != n/a ]] && ((vt > 0)); then
			vp=$((vu * 100 / vt))
			vram=$(awk -v u="$vu" -v t="$vt" -v p="$vp" 'BEGIN { printf "VRAM %.1f / %.1f GiB (%d%%)", u / 1024, t / 1024, p }')
		fi
	fi
	notify-send -a System "$summary" "$vram" >/dev/null 2>&1 || true
}

case ${1:-} in
vpn) vpn_status ;;
dnd) dnd_status ;;
music) music_status ;;
cpu) cpu_status ;;
ram) ram_status ;;
cpu-click) cpu_click ;;
ram-click) ram_click ;;
*)
	echo "usage: $0 vpn|dnd|music|cpu|ram|cpu-click|ram-click" >&2
	exit 2
	;;
esac
