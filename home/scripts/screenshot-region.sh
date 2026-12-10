#!/bin/sh
# Capture a region: freeze the screen, let slurp pick a rectangle, then save it
# and copy it. Bound to Print in home/programs/extra/hyprland.lua.
#
# This file only freezes the screen and hands the work to
# screenshot-region-body.sh, which wayfreeze's after-freeze shell sources. The
# split is deliberate: `sh -n` and shellcheck see a single-quoted
# --after-freeze-cmd as an opaque string, so a mistake in a snippet would only
# appear when Print is pressed. As a file, scripts/check.sh parses it and the
# flake's shellcheck and shfmt checks lint it like every other script.
#
# The trap that unfreezes the screen is installed here, before the body is
# sourced, so even a syntax error in the body releases wayfreeze instead of
# leaving the screen frozen with no way back.
#
# This script execs wayfreeze, so WAYFREEZE_PID is the overlay itself and the
# trap can dismiss exactly this capture. `pkill -x wayfreeze` used to kill every
# instance, so a second shot started while one was open would unfreeze the first
# one's screen. The pkill stays only as a fallback for the case where wayfreeze
# does not survive as the exec'd process.
script_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd) || exit 1
export WAYFREEZE_PID=$$
export WAYFREEZE_SCRIPT_DIR="$script_dir"

# The snippet runs in the shell wayfreeze spawns later, not in this one, so the
# single quotes and the deferred $WAYFREEZE_* are intended.
# shellcheck disable=SC2016
exec wayfreeze --hide-cursor --after-freeze-cmd '
	# Whatever happens below, never leave the screen frozen.
	trap "kill \"$WAYFREEZE_PID\" 2>/dev/null || pkill -x wayfreeze" EXIT

	. "$WAYFREEZE_SCRIPT_DIR/screenshot-region-body.sh"
'
