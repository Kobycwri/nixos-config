#!/bin/sh
# Toggle the wired link between its two static addresses in the running
# system, without a rebuild: 192.168.0.136/22 and 192.168.0.201/22.
#
# The change goes through systemd-networkd, not `ip addr`: a runtime drop-in
# under /run resets the address list from hosts/nixos/network.nix and sets the
# other address, then networkd reloads and reconfigures the link. The new
# address is added while the old one stays, and the old one is removed only
# after the new one is up; a failed switch restores the old address instead of
# leaving the link with none. The choice lasts until the next reboot, when the
# address in hosts/nixos/network.nix applies again. Changing the address needs
# root, so the script re-runs itself with run0, the repo's elevation tool,
# which asks polkit once.
set -eu

# run0 may start with a minimal PATH; the system profile is where NixOS puts
# ip and networkctl. Appending keeps a test stub earlier on PATH.
PATH="${PATH:-}:/run/current-system/sw/bin"
export PATH

iface=enp34s0
ip_a=192.168.0.136/22
ip_b=192.168.0.201/22
# Overridable only so scripts/test-scripts.sh can write the drop-in somewhere
# other than /run without root and shorten the reconfigure wait.
dropin=${IP_TOGGLE_DROPIN:-/run/systemd/network/10-enp34s0.network.d/99-ip-toggle.conf}
tries=${IP_TOGGLE_TRIES:-50}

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

# Write the drop-in with a reset Address= line (so the main .network list is
# replaced) followed by each given address.
write_dropin() {
	tmp=$(mktemp "${dropin}.XXXXXX") || exit 1
	trap 'rm -f "$tmp"' EXIT HUP INT TERM
	{
		printf '# Written by ~/.scripts/ip-toggle.sh; cleared by reboot.\n'
		printf '[Network]\nAddress=\n'
		for addr in "$@"; do
			printf 'Address=%s\n' "$addr"
		done
	} >"$tmp"
	# networkd runs as the unprivileged systemd-network user and must read the
	# drop-in; mktemp creates it 0600, so make it world-readable before the
	# move, and keep the directory readable too.
	chmod 0644 "$tmp"
	mv -f "$tmp" "$dropin"
	trap - EXIT HUP INT TERM
}

# Wait until <needed> is on the link and, when <forbidden> is given, gone.
wait_for() {
	i=0
	while [ "$i" -lt "$tries" ]; do
		if has_address "$1" && { [ -z "${2:-}" ] || ! has_address "$2"; }; then
			return 0
		fi
		i=$((i + 1))
		sleep 0.1
	done
	return 1
}

# Apply the current drop-in and wait for the wanted address state.
apply() {
	networkctl reload || return 1
	networkctl reconfigure "$iface" || return 1
	wait_for "$@"
}

# Restore the old address so a failed switch cannot leave the link without one.
rollback() {
	write_dropin "$old" || return 1
	apply "$old"
}

mkdir -p "${dropin%/*}"
chmod 0755 "${dropin%/*}"

# Add the new address while the old one stays; only then drop the old one.
write_dropin "$old" "$new"
if ! apply "$new"; then
	rollback || true
	printf 'ip-toggle: could not add %s to %s; kept %s (is systemd-networkd running?)\n' "$new" "$iface" "$old" >&2
	exit 1
fi

write_dropin "$new"
if ! apply "$new" "$old"; then
	rollback || true
	printf 'ip-toggle: could not remove %s from %s after adding %s; restored %s\n' "$old" "$iface" "$new" "$old" >&2
	exit 1
fi

printf '%s: %s -> %s\n' "$iface" "$old" "$new"
