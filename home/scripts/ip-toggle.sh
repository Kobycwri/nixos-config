#!/bin/sh
# Toggle the wired link between its two static addresses in the running
# system, without a rebuild: 192.168.0.136/22 and 192.168.0.201/22.
#
# The change goes through systemd-networkd, not `ip addr`: a runtime drop-in
# under /run resets the address list from hosts/nixos/network.nix and sets the
# other address, then networkd reloads and reconfigures the link. The choice
# lasts until the next reboot, when the address in hosts/nixos/network.nix
# applies again. Changing the address needs root, so the script re-runs itself
# with run0, the repo's elevation tool, which asks polkit once.
set -eu

# run0 may start with a minimal PATH; the system profile is where NixOS puts
# ip and networkctl. Appending keeps a test stub earlier on PATH.
PATH="${PATH:-}:/run/current-system/sw/bin"
export PATH

iface=enp34s0
ip_a=192.168.0.136/22
ip_b=192.168.0.201/22
# Overridable only so scripts/test-scripts.sh can write the drop-in somewhere
# other than /run without root.
dropin=${IP_TOGGLE_DROPIN:-/run/systemd/network/10-enp34s0.network.d/99-ip-toggle.conf}

has_address() {
	ip -4 -o address show dev "$iface" | awk '{print $4}' | grep -Fqx "$1"
}

if [ "$(id -u)" -ne 0 ] && [ -z "${IP_TOGGLE_ELEVATED:-}" ]; then
	self=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)/$(basename -- "$0")
	exec run0 --setenv=IP_TOGGLE_ELEVATED=1 "$self" "$@"
fi

if has_address "$ip_a"; then
	old=$ip_a
	new=$ip_b
elif has_address "$ip_b"; then
	old=$ip_b
	new=$ip_a
else
	printf 'ip-toggle: %s has neither %s nor %s\n' "$iface" "$ip_a" "$ip_b" >&2
	exit 1
fi

mkdir -p "${dropin%/*}"
tmp=$(mktemp "${dropin}.XXXXXX") || exit 1
trap 'rm -f "$tmp"' EXIT HUP INT TERM
{
	printf '# Written by ~/.scripts/ip-toggle.sh; cleared by reboot.\n'
	# The empty Address= resets the list from the main .network file, so the
	# old address is removed on reconfigure rather than kept beside the new one.
	printf '[Network]\nAddress=\nAddress=%s\n' "$new"
} >"$tmp"
mv -f "$tmp" "$dropin"
trap - EXIT HUP INT TERM

networkctl reload
networkctl reconfigure "$iface"

# Reconfigure is asynchronous; report only once the new address is actually on
# the link and the old one is gone.
i=0
while [ "$i" -lt 50 ]; do
	if has_address "$new" && ! has_address "$old"; then
		printf '%s: %s -> %s\n' "$iface" "$old" "$new"
		exit 0
	fi
	i=$((i + 1))
	sleep 0.1
done
printf 'ip-toggle: %s did not change from %s to %s (is systemd-networkd running?)\n' "$iface" "$old" "$new" >&2
exit 1
