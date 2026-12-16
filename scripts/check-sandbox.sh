#!/usr/bin/env bash
# Assertions against the installed freebuff sandbox. Host only.
#
# The share parser and the wrapper's static lists are checked anywhere by
# scripts/test-scripts.sh. What remains here needs a real kernel and the
# installed wrapper: a read-only /, and the refusals before bubblewrap starts.
# It MUST run on the host. Inside freebuff-box the seccomp filter and the
# replaced /run take away the namespaces bwrap needs, so the run exits 2 rather
# than reporting a skip as a pass.
#
#   ./scripts/check-sandbox.sh
#
# Exit status: 0 every check passed, 1 a check failed, 2 it cannot run here (no
# bwrap namespace or no installed wrapper).
set -euo pipefail

root=$(git rev-parse --show-toplevel)
cd "$root"

passed=0
failed=0
pass() {
	printf 'ok    %s\n' "$1"
	passed=$((passed + 1))
}
fail() {
	printf 'FAIL  %s\n' "$1" >&2
	failed=$((failed + 1))
}

wrapper=$(command -v freebuff-box || true)
if [ -z "$wrapper" ]; then
	echo "check-sandbox: freebuff-box is not on PATH; switch first and run this on the host" >&2
	exit 2
fi
# bwrap is not in the system profile, so a host shell has no `bwrap` on PATH;
# the copy that matters is the one the installed wrapper puts on the PATH of
# the sandbox it builds. Read it out of the wrapper and probe with that, so the
# check needs no extra package and tests the exact binary the sandbox runs.
bwrap=$(command -v bwrap || true)
if [ -z "$bwrap" ]; then
	bwrap_dir=$(grep -oE '/nix/store/[0-9a-z]+-bubblewrap-[^/:]+/bin' "$wrapper" | head -n 1 || true)
	[ -n "$bwrap_dir" ] && bwrap="$bwrap_dir/bwrap"
fi
if [ -z "$bwrap" ] || [ ! -x "$bwrap" ]; then
	echo "check-sandbox: no bwrap to probe with (not on PATH and not in the installed wrapper)" >&2
	exit 2
fi
if ! "$bwrap" --ro-bind / / --dev /dev --proc /proc true 2>/dev/null; then
	echo "check-sandbox: bubblewrap cannot create a namespace here; run this on the host" >&2
	exit 2
fi

echo "== write protection =="
sh_bin=$(command -v sh)
if "$bwrap" --ro-bind / / --dev /dev --proc /proc "$sh_bin" -c 'touch /sandbox-write-test' 2>/dev/null; then
	fail "a read-only / accepted a write"
	rm -f /sandbox-write-test
else
	pass "a read-only / refuses writes"
fi

echo "== wrapper refusals =="
refused() {
	local label=$1 dir=$2
	shift 2
	if (cd "$dir" && env "$@" "$wrapper" </dev/null >/dev/null 2>&1); then
		fail "freebuff-box accepted $label"
	else
		pass "freebuff-box refuses $label"
	fi
}
refused "/" /
refused "\$HOME" "$HOME"
refused "/run" /run
refused "FREEBUFF_BOX_SHARE=\$HOME" "$root" "FREEBUFF_BOX_SHARE=$HOME"
refused "FREEBUFF_BOX_SHARE=/" "$root" "FREEBUFF_BOX_SHARE=/"
refused "FREEBUFF_BOX_SHARE=/run" "$root" "FREEBUFF_BOX_SHARE=/run"
refused "FREEBUFF_BOX_SHARE=/tmp" "$root" "FREEBUFF_BOX_SHARE=/tmp"

echo "== $passed passed, $failed failed =="
[ "$failed" -eq 0 ]
