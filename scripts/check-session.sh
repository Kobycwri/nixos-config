#!/usr/bin/env bash
# Apply the checked-in Hyprland config to the running session and report what
# the compositor complains about afterwards.
#
# The `lua` flake check loads the config with `Hyprland --verify-config`, which
# catches a syntax error, an unknown config key and a bad `hl.*` argument
# without starting a compositor. Only a live session proves the config applies.
# This is kept out of check.sh on purpose: a routine check must not reload the
# compositor the user is working in.
#
# Host only. Exit status: 0 reloaded cleanly, 1 the config has errors, 2 there
# is no running session to reload (a skip, not a pass).
set -euo pipefail

if ! hyprctl version >/dev/null 2>&1; then
	echo "check-session: no running Hyprland session for this user (HYPRLAND_INSTANCE_SIGNATURE unset?)" >&2
	exit 2
fi

echo "== reload =="
hyprctl reload

# Hyprland prints nothing when the config loaded cleanly, and older releases
# said "no errors", so either passes. Anything else is reported verbatim and
# fails, since there is no exit status to rely on.
# A failing hyprctl is reported rather than ending the script with the pipe's
# status and no message, which is what `set -e` would do.
if ! errors=$(hyprctl configerrors 2>&1 | sed -e 's/[[:space:]]*$//'); then
	echo "hyprctl configerrors did not run (is the compositor still up?)" >&2
	exit 1
fi
if [ -n "$errors" ] && [ "$errors" != "no errors" ]; then
	echo "== config errors ==" >&2
	printf '%s\n' "$errors" >&2
	exit 1
fi

echo "== session reloaded, no config errors =="
