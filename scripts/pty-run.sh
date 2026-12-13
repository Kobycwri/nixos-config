#!/usr/bin/env bash
# Run a command with a pseudo-terminal attached.
#
# Programs that branch on isatty cannot be checked without one. Nushell is the
# case that came up: its launch banner only prints in a real REPL, and a plain
#
#   nu -i < /dev/null
#
# fails with "Nushell launched as a REPL, but STDIN is not a TTY". The same
# applies to foot, fuzzel and anything else that draws a full-screen UI.
#
#   ./scripts/pty-run.sh nu
#   ./scripts/pty-run.sh --plain nu -i        # loggable, escape codes stripped
#
# Interactive programs write their state on first launch (nushell creates
# ~/.config/nushell/*.nu), so probe with a throwaway config home:
#
#   XDG_CONFIG_HOME=$(mktemp -d) ./scripts/pty-run.sh --plain nu
set -euo pipefail

plain=0
if [ "${1:-}" = "--plain" ]; then
	plain=1
	shift
fi

if [ "$#" -eq 0 ]; then
	echo "usage: $0 [--plain] <command> [args...]" >&2
	exit 2
fi

# `script -c` does not use /bin/sh: it runs the string through $SHELL, which on
# this host is nushell, so a POSIX-quoted command line arrives as nushell syntax
# ("unclosed delimiter"). Force the bash this script runs under: `%q` is bash's
# quoting, so the shell that parses the string is the one that produced it. It
# is resolved through PATH because NixOS has no /bin/bash. dash accepts `$'...'`
# today, but that is an extension rather than something to rely on.
bash_bin=$(command -v bash)
command_string=$(printf '%q ' "$@")

if [ "$plain" -eq 1 ]; then
	# CSI (colours, cursor moves) and OSC (window/title, hyperlinks) sequences,
	# then the carriage returns a pty leaves on every line. OSC ends with BEL or
	# with ST (ESC backslash), and terminals emit both.
	SHELL=$bash_bin script -qec "$command_string" /dev/null |
		sed \
			-e 's/\x1b\[[0-9;?]*[a-zA-Z]//g' \
			-e 's/\x1b\][^\x07]*\x07//g' \
			-e 's/\x1b\][^\x1b]*\x1b\\//g' \
			-e 's/\r$//'
else
	SHELL=$bash_bin exec script -qec "$command_string" /dev/null
fi
