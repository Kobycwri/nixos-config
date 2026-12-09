#!/usr/bin/env bash
# Read-only smoke test for the state a `nixos-rebuild switch` is supposed to
# produce. Nothing here changes the system: it only asks the running session and
# the store whether the configuration arrived.
#
# scripts/check.sh proves the config evaluates and builds; scripts/check-session.sh
# proves Hyprland accepts it. Neither can tell you that /etc/shells was updated,
# that the Noctalia unit actually started, or that no unit failed on boot -- and
# those are exactly the things that were checked by hand after every switch.
#
#   ./scripts/post-switch.sh
#
# Exits non-zero if any check fails. Checks that cannot run (no Hyprland session,
# no systemd user manager) are reported as skipped instead of failing.
set -euo pipefail

failed=0

pass() { printf 'ok    %s\n' "$1"; }
fail() {
	printf 'FAIL  %s\n' "$1"
	failed=1
}
skip() { printf 'skip  %s (%s)\n' "$1" "$2"; }

# Noctalia keeps a single-instance lock, so a copy started by Hyprland's old
# `exec` (before it became a unit) makes the unit exit 1 with "already running".
# That is a stale session, not a broken unit, and only a relogin fixes it. The
# process is the home-manager wrapper, so comm reads ".noctalia-wrapped"
# (truncated to 15 bytes), not "noctalia".
noctalia_running() {
	local comm
	for comm in /proc/[0-9]*/comm; do
		case $(cat "$comm" 2>/dev/null) in
		*noctalia*) return 0 ;;
		esac
	done
	return 1
}

echo "== login shell =="
user_shell=$(getent passwd main | cut -d: -f7)
if [ -z "$user_shell" ]; then
	fail "user main has no passwd entry"
elif grep -qxF "$user_shell" /etc/shells; then
	pass "main's login shell $user_shell is listed in /etc/shells"
else
	fail "main's login shell '$user_shell' is not in /etc/shells (chsh and sudo would refuse it)"
fi

echo "== system units =="
# --plain keeps the legend off, so an empty result really means "none failed".
if ! failed_units=$(systemctl --failed --no-legend --plain 2>/dev/null); then
	fail "systemctl --failed did not run"
elif [ -z "$failed_units" ]; then
	pass "no failed system units"
else
	fail "failed system units:"
	printf '%s\n' "$failed_units"
fi

echo "== noctalia =="
# `systemctl --user` needs a user manager bus; it is absent when this runs from a
# plain SSH login rather than the desktop session.
if ! systemctl --user show-environment >/dev/null 2>&1; then
	skip "noctalia.service" "no systemd user manager for this user"
elif state=$(systemctl --user is-active noctalia 2>/dev/null) && [ "$state" = active ]; then
	pass "noctalia.service is active"
elif noctalia_running; then
	skip "noctalia.service" "a noctalia from before the switch holds the instance lock; relogin to hand it to the unit"
else
	fail "noctalia.service is ${state:-unknown} (systemctl --user status noctalia)"
fi

echo "== Hyprland config =="
if [ -z "${HYPRLAND_INSTANCE_SIGNATURE:-}" ]; then
	skip "hyprctl configerrors" "HYPRLAND_INSTANCE_SIGNATURE is not set"
else
	# Hyprland prints nothing for a clean config and older releases said
	# "no errors", so both pass; anything else is reported and fails, since
	# there is no exit status to rely on.
	config_errors=$(hyprctl configerrors 2>&1 | sed -e 's/[[:space:]]*$//')
	if [ -z "$config_errors" ] || [ "$config_errors" = "no errors" ]; then
		pass "hyprctl reports no config errors"
	else
		fail "hyprctl configerrors:"
		printf '%s\n' "$config_errors"
	fi
fi

echo "== generation diff =="
# The previous system generation, so a package that silently disappeared reads as
# a removal here instead of surfacing weeks later as a missing command. This is
# `nix store diff-closures`, which is built in -- nvd only prettifies it, and
# asking nvd here would drag a devShell into a read-only smoke test.
prev_generation=$(
	find /nix/var/nix/profiles -maxdepth 1 -name 'system-*-link' -printf '%f\n' 2>/dev/null |
		sed -n 's/^system-\([0-9]\+\)-link$/\1/p' | sort -n | tail -n 2 | head -n 1
)
generations=$(
	find /nix/var/nix/profiles -maxdepth 1 -name 'system-*-link' -printf '%f\n' 2>/dev/null |
		sed -n 's/^system-\([0-9]\+\)-link$/\1/p' | wc -l
)
if [ "$generations" -lt 2 ]; then
	skip "generation diff" "only one system generation exists"
elif [ ! -e "/nix/var/nix/profiles/system-$prev_generation-link" ]; then
	skip "generation diff" "previous generation not found"
else
	# diff-closures exits 1 when the closures differ, which is the normal case
	# after a switch; only its output matters here.
	nix store diff-closures "/nix/var/nix/profiles/system-$prev_generation-link" /run/current-system || true
fi

if [ "$failed" -ne 0 ]; then
	echo "== some checks failed ==" >&2
	exit 1
fi

echo "== switched state looks correct =="
