#!/bin/sh
# Capture a region: freeze the screen with wayfreeze, let slurp pick a
# rectangle, then run screenshot-region-body.sh to save and copy it.
# Bound to Print in modules/desktop/hyprland.lua.
#
# The body is sourced from wayfreeze's after-freeze shell: a syntax error in a
# single-quoted --after-freeze-cmd would pass `sh -n` and the linter unchecked.
# The trap below unfreezes the screen even if sourcing it fails. This script
# execs wayfreeze, so WAYFREEZE_PID is the overlay itself and a second capture
# cannot dismiss the wrong instance.
script_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd) || exit 1
export WAYFREEZE_PID=$$
export WAYFREEZE_SCRIPT_DIR="$script_dir"

# The snippet runs later in the shell wayfreeze spawns, so the single quotes
# and the deferred $WAYFREEZE_* are intended.
# shellcheck disable=SC2016
exec wayfreeze --hide-cursor --after-freeze-cmd '
	trap "kill \"$WAYFREEZE_PID\" 2>/dev/null || pkill -x wayfreeze" EXIT

	. "$WAYFREEZE_SCRIPT_DIR/screenshot-region-body.sh"
'
