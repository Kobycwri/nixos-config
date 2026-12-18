#!/usr/bin/env bash
# Sourced by freebuff-box.sh. Turns FREEBUFF_BOX_SHARE into the paths to bind
# and the bwrap arguments for them.
#
# The wrapper used to inline this loop, which meant the only way to test the
# newline folding or the refusal rules was to launch a real sandbox. Keeping it
# here lets scripts/test-scripts.sh call it with fixtures and
# scripts/check-sandbox.sh try the refusals against the installed wrapper; both
# exercise the same code the wrapper runs.
#
# parse_shares <spec> <home> <box_home> <state>
#   sets `shares` and `share_args` on success (empty when the spec is empty)
#   prints the same diagnostics as the wrapper and returns 2 on a bad entry
#
# The names are not the wrapper's host_home/sandbox_home/freebuff_state on
# purpose: it declares those readonly, and `local` on a readonly global is a
# runtime error. scripts/test-scripts.sh runs this function beside those names
# to keep the clash from coming back.
# One masked root per line. freebuff-box.sh hides each one and parse_shares
# refuses a share that contains one.
masked_roots() {
	printf '%s\n' /run /tmp /var/tmp /mnt /media /root /srv
}

# True when `share` is `/`, or equals or is an ancestor of `path`. The
# trailing-slash case pattern alone misses `/` (it becomes `//*`), so `/` is
# handled first.
share_covers() {
	local share=$1 path=$2
	if [ "$share" = "/" ]; then
		return 0
	fi
	case "$path" in
	"$share" | "$share"/*) return 0 ;;
	esac
	return 1
}

parse_shares() {
	local spec=$1 home=$2 box_home=$3 state=$4
	local -a requested
	local -a masked
	local requested share hidden

	shares=()
	share_args=()
	[ -n "$spec" ] || return 0
	mapfile -t masked < <(masked_roots)

	# `read -a` stops at the first newline, so fold them into spaces first;
	# the value is whitespace-separated and a path with a space cannot be told
	# apart from two paths.
	read -r -a requested <<<"${spec//$'\n'/ }"
	for requested in "${requested[@]}"; do
		share=$(realpath -e -- "$requested" 2>/dev/null) || {
			printf '[freebuff-box] FREEBUFF_BOX_SHARE: no such path: %s\n' "$requested" >&2
			return 2
		}
		if [ ! -d "$share" ]; then
			printf '[freebuff-box] FREEBUFF_BOX_SHARE: not a directory: %s\n' "$share" >&2
			return 2
		fi
		if [ "$share" = "/" ]; then
			printf '[freebuff-box] refusing to share /: it contains every masked path\n' >&2
			return 2
		fi
		for hidden in "$home" "$box_home" "$state"; do
			if share_covers "$share" "$hidden"; then
				printf '[freebuff-box] refusing to share %s: it contains %s\n' "$share" "$hidden" >&2
				return 2
			fi
		done
		# The wrapper masks these trees before the share binds run, so sharing
		# one (or an ancestor) would put the host tree back over its tmpfs.
		for hidden in "${masked[@]}"; do
			if share_covers "$share" "$hidden"; then
				printf '[freebuff-box] refusing to share %s: it contains the masked path %s\n' "$share" "$hidden" >&2
				return 2
			fi
		done
		shares+=("$share")
		share_args+=(--bind "$share" "$share")
	done
}
