#!/usr/bin/env bash
# Software brightness (SUPER+F5/F6) and colour temperature (SUPER+SHIFT+F5/F6).
# The daemon starts on the first key that changes something and stops once
# brightness is back at 100% and temperature at 6500 K. Cooling is capped at
# 6500 K, and a notification shows both values with a bar for the brightness.
set -euo pipefail

case ${1:-} in
dim) method=UpdateBrightness sig=d delta=-0.02 ;;
bright) method=UpdateBrightness sig=d delta=+0.02 ;;
warmer) method=UpdateTemperature sig=n delta=-100 ;;
cooler) method=UpdateTemperature sig=n delta=+100 ;;
*)
	echo "usage: $0 dim|bright|warmer|cooler" >&2
	exit 2
	;;
esac

if [[ -z ${XDG_RUNTIME_DIR:-} ]]; then
	echo "gammarelay: XDG_RUNTIME_DIR is unset; run this from the Hyprland session" >&2
	exit 1
fi

# Repeated key presses run the script in parallel; hold the lock until done.
exec 9>"$XDG_RUNTIME_DIR/gammarelay.lock" || exit 1
flock 9

service=rs.wl-gammarelay
object=/
interface=rs.wl.gammarelay
id_file="$XDG_RUNTIME_DIR/osd.notification-id"

running() {
	busctl --user -- get-property "$service" "$object" "$interface" Brightness >/dev/null 2>&1
}

read_props() {
	brightness=$(busctl --user -- get-property "$service" "$object" "$interface" Brightness | awk '{print $2}')
	temperature=$(busctl --user -- get-property "$service" "$object" "$interface" Temperature | awk '{print $2}')
}

apply() {
	busctl --user -- call "$service" "$object" "$interface" "$method" "$sig" "$delta" >/dev/null
}

stop_daemon() {
	pkill -f '(^|/)wl-gammarelay-rs( |$)' || true
}

notify() {
	local text=$1 value=${2:-} id='' last_id=''
	local args=(-a OSD -p)
	# mako draws the freedesktop `value` hint (0-100) as a progress bar.
	if [[ -n $value ]]; then
		args+=(-h "int:value:$value")
	fi
	if [[ -r $id_file ]]; then
		read -r last_id <"$id_file" || last_id=
	fi
	if [[ $last_id =~ ^[1-9][0-9]*$ ]]; then
		args+=(-r "$last_id")
	fi
	id=$(notify-send "${args[@]}" "$text" 2>/dev/null || true)
	if [[ $id =~ ^[0-9]+$ ]]; then
		printf '%s\n' "$id" >"$id_file" 2>/dev/null || true
	fi
}

show_state() {
	local percent
	percent=$(awk -v b="$brightness" 'BEGIN { printf "%d", b * 100 + 0.5 }')
	notify "Brightness ${percent}% · ${temperature} K" "$percent"
}

started=0
if ! running; then
	# With no daemon the screen is at full brightness and 6500 K, so bright
	# and cooler change nothing.
	if [[ ($method == UpdateBrightness && $delta == +0.02) || ($method == UpdateTemperature && $delta == +100) ]]; then
		brightness=1
		temperature=6500
		show_state
		exit 0
	fi
	# Detach from the keybind and drop the lock fd so the daemon cannot hold it.
	setsid wl-gammarelay-rs >/dev/null 2>&1 9>&- &
	started=1
	for _ in {1..50}; do
		running && break
		sleep 0.05
	done
	if ! running; then
		echo "gammarelay: wl-gammarelay-rs did not start" >&2
		exit 1
	fi
fi

if ((started)); then
	# The D-Bus name appears before the Wayland output is bound; the first
	# Update* call is a no-op until then, so repeat until the value moves.
	applied=0
	for _ in {1..50}; do
		apply
		read_props
		if [[ $method == UpdateBrightness ]]; then
			if awk -v b="$brightness" 'BEGIN { exit !(b < 0.999) }'; then
				applied=1
				break
			fi
		elif [[ $temperature != 6500 ]]; then
			applied=1
			break
		fi
		sleep 0.05
	done
	if ((applied == 0)); then
		stop_daemon
		echo "gammarelay: colour update did not take effect" >&2
		exit 1
	fi
else
	read_props
	# Cap the colour temperature at 6500 K: cooler must not make the screen
	# bluer than neutral.
	if [[ $method == UpdateTemperature && $delta == +100 ]] &&
		awk -v t="$temperature" 'BEGIN { exit !(t >= 6500) }'; then
		:
	else
		apply
		read_props
	fi
fi

show_state

if awk -v b="$brightness" 'BEGIN { exit !(b >= 0.999) }' && [[ $temperature == 6500 ]]; then
	stop_daemon
fi
