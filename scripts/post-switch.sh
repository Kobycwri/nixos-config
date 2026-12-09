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

if [ "$failed" -ne 0 ]; then
	echo "== some checks failed ==" >&2
	exit 1
fi

echo "== switched state looks correct =="
