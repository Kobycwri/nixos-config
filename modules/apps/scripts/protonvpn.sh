#!/usr/bin/env bash
# Proton VPN profile switcher for the wg-quick tunnel `proton`.
#
# Profiles are downloaded Proton WireGuard .conf files kept outside the store
# in /etc/wireguard/protonvpn. Connecting copies the chosen profile over
# /etc/wireguard/proton.conf (what the wg-quick-proton unit reads), stopping the
# current tunnel first and restoring the old config if the new one fails to
# start. The "Proton VPN" app entry runs `switch`, which picks a profile with
# fuzzel. Background: docs/user.md
set -euo pipefail

# run0 may start with a minimal PATH; the system profile is where NixOS puts
# systemctl, install and run0. Appending keeps test stubs earlier on PATH.
PATH="${PATH:-}:/run/current-system/sw/bin"
export PATH

unit=wg-quick-proton
profiles_dir=${PROTONVPN_DIR:-/etc/wireguard/protonvpn}
conf=${PROTONVPN_CONF:-/etc/wireguard/proton.conf}
# Written as root after a successful connect; the name is not secret, so the
# launcher can read which profile is up.
active_file=${PROTONVPN_ACTIVE:-/run/protonvpn-active}

usage() {
	cat <<'EOF'
usage: protonvpn.sh <command>

  list               list profiles for the launcher (tabs split title/description)
  connect <profile>  connect to a profile, stopping the current tunnel first
  disconnect         stop the tunnel
  switch             pick a profile with fuzzel and connect
  status             print the connected profile, if any

Profiles are .conf files in /etc/wireguard/protonvpn; the file name without
.conf is the profile name shown in the launcher.
EOF
}

notify() {
	if command -v notify-send >/dev/null 2>&1; then
		notify-send "$@" 2>/dev/null || true
	fi
}

tunnel_active() {
	systemctl is-active --quiet "$unit"
}

connected_profile() {
	if tunnel_active && [ -r "$active_file" ]; then
		head -n 1 -- "$active_file"
	fi
}

profile_names() {
	shopt -s nullglob
	local files=("$profiles_dir"/*.conf)
	local file
	for file in "${files[@]}"; do
		basename -- "$file" .conf
	done
}

valid_profile() {
	case $1 in
	'' | *[!A-Za-z0-9._-]*) return 1 ;;
	esac
	[ -f "$profiles_dir/$1.conf" ]
}

# Parse a launcher line: dmenu entries may carry a tab-separated description.
selection_key() {
	printf '%s\n' "${1%%$'\t'*}"
}

cmd_list() {
	local current name
	current=$(connected_profile)
	if tunnel_active; then
		printf 'disconnect\tStop the active Proton VPN tunnel\n'
	fi
	while IFS= read -r name; do
		[ -n "$name" ] || continue
		if [ -n "$current" ] && [ "$name" = "$current" ]; then
			printf '%s\tconnected\n' "$name"
		else
			printf '%s\n' "$name"
		fi
	done < <(profile_names)
}

elevate() {
	local self
	self=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)/$(basename -- "$0")
	exec run0 --setenv=PROTONVPN_ELEVATED=1 "$self" "$@"
}

cmd_connect() {
	local key profile backup had_old=0 was_active=0 old_profile=""
	if [ "$#" -ne 1 ] || [ -z "$1" ]; then
		printf 'protonvpn: connect needs a profile name\n' >&2
		exit 2
	fi
	key=$(selection_key "$1")
	if [ "$key" = disconnect ]; then
		cmd_disconnect
		return
	fi
	if ! valid_profile "$key"; then
		printf 'protonvpn: no profile %s in %s\n' "$key" "$profiles_dir" >&2
		notify -u critical "Proton VPN" "No profile '$key' in $profiles_dir"
		exit 1
	fi
	profile="$profiles_dir/$key.conf"

	if [ "$(id -u)" -ne 0 ] && [ -z "${PROTONVPN_ELEVATED:-}" ]; then
		local out
		if tunnel_active && [ "$(connected_profile)" = "$key" ]; then
			printf 'protonvpn: already connected to %s\n' "$key"
			notify "Proton VPN" "Already connected to $key"
			return 0
		fi
		if out=$(elevate connect "$key" 2>&1); then
			printf '%s\n' "$out"
			notify "Proton VPN" "Connected to $key"
		else
			printf '%s\n' "$out" >&2
			notify -u critical "Proton VPN" "Could not connect to $key"
			exit 1
		fi
		return 0
	fi

	if tunnel_active; then
		was_active=1
		old_profile=$(connected_profile)
		if [ "$old_profile" = "$key" ]; then
			printf 'protonvpn: already connected to %s\n' "$key"
			return 0
		fi
		if ! systemctl stop "$unit"; then
			printf 'protonvpn: could not stop %s\n' "$unit" >&2
			return 1
		fi
	fi

	mkdir -p -- "${conf%/*}"
	backup=$(mktemp "${conf}.XXXXXX")
	if [ -f "$conf" ]; then
		cp -p -- "$conf" "$backup"
		had_old=1
	fi
	if ! install -m 600 -- "$profile" "$conf" || ! systemctl start "$unit"; then
		# Put the old config back and try to restore the tunnel that was up.
		if [ "$had_old" -eq 1 ]; then
			cp -p -- "$backup" "$conf"
		else
			rm -f -- "$conf"
		fi
		rm -f -- "$active_file"
		if [ "$was_active" -eq 1 ] && systemctl start "$unit"; then
			if [ -n "$old_profile" ]; then
				printf '%s\n' "$old_profile" >"$active_file"
				chmod 644 -- "$active_file"
			fi
		fi
		rm -f -- "$backup"
		printf 'protonvpn: could not start %s with profile %s\n' "$unit" "$key" >&2
		return 1
	fi
	rm -f -- "$backup"
	printf '%s\n' "$key" >"$active_file"
	chmod 644 -- "$active_file"
	printf 'protonvpn: connected to %s\n' "$key"
}

cmd_disconnect() {
	if [ "$(id -u)" -ne 0 ] && [ -z "${PROTONVPN_ELEVATED:-}" ]; then
		local out
		if ! tunnel_active; then
			printf 'protonvpn: not connected\n'
			notify "Proton VPN" "Not connected"
			return 0
		fi
		if out=$(elevate disconnect 2>&1); then
			printf '%s\n' "$out"
			notify "Proton VPN" "Disconnected"
		else
			printf '%s\n' "$out" >&2
			notify -u critical "Proton VPN" "Could not disconnect"
			return 1
		fi
		return 0
	fi
	if tunnel_active && ! systemctl stop "$unit"; then
		printf 'protonvpn: could not stop %s\n' "$unit" >&2
		return 1
	fi
	rm -f -- "$active_file"
	printf 'protonvpn: disconnected\n'
}

cmd_switch() {
	local lines choice
	lines=$(cmd_list)
	if [ -z "$lines" ] && ! tunnel_active; then
		printf 'protonvpn: no profiles in %s\n' "$profiles_dir" >&2
		notify -u critical "Proton VPN" "No profiles in $profiles_dir"
		return 1
	fi
	if ! command -v fuzzel >/dev/null 2>&1; then
		printf 'protonvpn: fuzzel not found; run: protonvpn.sh connect <profile>\n' >&2
		notify -u critical "Proton VPN" "Launcher unavailable; use protonvpn.sh connect <profile>"
		return 1
	fi
	# --with-nth=1 shows the profile name; the tab description stays on the line
	# that fuzzel prints back.
	if ! choice=$(printf '%s\n' "$lines" | fuzzel --dmenu --with-nth=1 --prompt "Proton VPN "); then
		return 0
	fi
	if [ -z "$choice" ]; then
		return 0
	fi
	cmd_connect "$choice"
}

cmd_status() {
	if ! tunnel_active; then
		printf 'protonvpn: disconnected\n'
		return 0
	fi
	local current
	current=$(connected_profile)
	if [ -n "$current" ]; then
		printf 'protonvpn: connected to %s\n' "$current"
	else
		printf 'protonvpn: connected\n'
	fi
}

case ${1:-} in
list) cmd_list ;;
connect)
	shift
	cmd_connect "$@"
	;;
disconnect) cmd_disconnect ;;
switch) cmd_switch ;;
status) cmd_status ;;
-h | --help | help) usage ;;
*)
	usage >&2
	exit 2
	;;
esac
