#!/usr/bin/env bash
# Exercise the pure logic and static invariants in the user scripts.
#
# The checks prove syntax, style and evaluation, not behaviour: a wrong sed
# pattern or a broken share refusal only shows up when the retag, a screenshot
# keybind or a sandbox launch runs. These are the functions and lists that can
# be tested without beets, a compositor or bubblewrap, and each is sourced or
# read directly so a change is tested in the form it ships. Installed behaviour
# is scripts/check-sandbox.sh, which needs the host.
#
#   ./scripts/test-scripts.sh
#
# Plain bash, no test framework. `check.sh` runs it in its scripts stage; it
# can also be run alone.
set -euo pipefail

root=$(git rev-parse --show-toplevel)
cd "$root"

passed=0
failed=0
check() {
	local label=$1 expected=$2 actual=$3
	if [ "$expected" = "$actual" ]; then
		passed=$((passed + 1))
	else
		failed=$((failed + 1))
		printf 'FAIL  %s\n  expected: %s\n  actual:   %s\n' "$label" "$expected" "$actual" >&2
	fi
}
expect_pass() {
	local label=$1
	shift
	if "$@"; then
		passed=$((passed + 1))
	else
		failed=$((failed + 1))
		printf 'FAIL  %s\n' "$label" >&2
	fi
}
expect_fail() {
	local label=$1
	shift
	if "$@" 2>/dev/null; then
		failed=$((failed + 1))
		printf 'FAIL  %s (expected a refusal)\n' "$label" >&2
	else
		passed=$((passed + 1))
	fi
}

# shellcheck source=home/scripts/music-common.sh
. home/scripts/music-common.sh

check 'artist: channel suffix' 'Artist' "$(clean_artist 'Artist / Official Channel')"
check 'artist: vevo suffix' 'Artist' "$(clean_artist 'Artist - VEVO')"
check 'artist: repeated names' 'BAND-MAID, 小鳩ミク' "$(clean_artist 'BAND-MAID, BAND-MAID, 小鳩ミク')"
check 'artist: tags with glob characters' 'A*, B?' "$(clean_artist 'A*, B?')"
check 'title: official video' 'Song' "$(clean_title 'Song (Official Music Video)' '')"
check 'title: bracketed feat' 'Song' "$(clean_title 'Song (feat. X)' '')"
check 'title: video wording tail' 'Song' "$(clean_title 'Song Official Audio' '')"
check 'title: TV size marker' 'Deal with the devil' "$(clean_title 'Deal with the devil (TV size)' 'Tia')"
check 'title: anime version tail' 'Wild Side' "$(clean_title 'Wild Side -Anime ver.-' 'ALI')"
check 'title: artist prefix' 'SASUKE' "$(clean_title 'Jhariah - SASUKE' 'Jhariah')"
check 'title: artist credit tail' 'Song' "$(clean_title 'Song - Artist feat. X' 'Artist')"
check 'title: corner-bracket decoration' 'パラノイド' "$(clean_title '【歌ってみた】 パラノイド 【kradness】' '')"
check 'title: track number' 'Song' "$(clean_title '01. Song' '')"
check 'title: second separator is kept' 'Touhou - EastNewSound - Song' "$(clean_title 'Touhou - EastNewSound - Song' 'Nirvana')"
check 'music-retag: help lists dry-run' '1' "$(bash home/scripts/music-retag.sh --help | grep -c -- '-n, --dry-run, --list' || true)"
check 'music-retag: rejects extra arguments' '2' "$(
	bash home/scripts/music-retag.sh a b >/dev/null 2>&1
	echo $?
)"

# A single-file Nix interpolation puts music-retag.sh alone in the store, where
# it cannot source music-common.sh from its own directory; the wrappers must
# exec a directory copy that holds both.
expect_pass 'music-retag wrapper execs the scripts directory' grep -qF "exec \"\${scriptsDir}/music-retag.sh\"" home/programs/music.nix
expect_pass 'music-fetch wrapper execs the scripts directory' grep -qF "exec \"\${scriptsDir}/music-fetch.sh\"" home/programs/music.nix

# shellcheck source=home/scripts/screenshot-common.sh
. home/scripts/screenshot-common.sh

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# A complete PNG is the 8-byte header plus a file ending in the IEND chunk; the
# middle is irrelevant to the check.
printf '\x89PNG\r\n\x1a\nbodyIEND\xae\x42\x60\x82' >"$work/valid.png"
printf '\x89PNG\r\n\x1a\nbody' >"$work/truncated.png"
printf 'not a png' >"$work/text.png"
expect_pass 'png: complete file' png_complete "$work/valid.png"
expect_fail 'png: truncated file' png_complete "$work/truncated.png"
expect_fail 'png: non-PNG file' png_complete "$work/text.png"
expect_fail 'png: missing file' png_complete "$work/missing.png"

# shellcheck source=modules/agents/freebuff-share.sh
. modules/agents/freebuff-share.sh

mkdir -p "$work/a" "$work/b" "$work/home" "$work/sandbox" "$work/state"
: >"$work/file"

expect_pass 'shares: empty spec' parse_shares '' "$work/home" "$work/sandbox" "$work/state"
check 'shares: empty spec has no entries' '0' "${#shares[@]}"

expect_pass 'shares: one path' parse_shares "$work/a" "$work/home" "$work/sandbox" "$work/state"
check 'shares: one entry' '1' "${#shares[@]}"
check 'shares: one bind' '3' "${#share_args[@]}"

two="$work/a
$work/b"
expect_pass 'shares: newline-separated' parse_shares "$two" "$work/home" "$work/sandbox" "$work/state"
check 'shares: two entries' '2' "${#shares[@]}"
check 'shares: two binds' '6' "${#share_args[@]}"

expect_fail 'shares: missing path' parse_shares "$work/missing" "$work/home" "$work/sandbox" "$work/state"
expect_fail 'shares: file is not a directory' parse_shares "$work/file" "$work/home" "$work/sandbox" "$work/state"
expect_fail "shares: \$HOME is refused" parse_shares "$work/home" "$work/home" "$work/sandbox" "$work/state"
expect_fail "shares: ancestor of \$HOME is refused" parse_shares "$work" "$work/home" "$work/sandbox" "$work/state"
expect_fail 'shares: sandbox home is refused' parse_shares "$work/sandbox" "$work/home" "$work/sandbox" "$work/state"
expect_fail 'shares: freebuff state is refused' parse_shares "$work/state" "$work/home" "$work/sandbox" "$work/state"
expect_fail 'shares: / is refused' parse_shares / "$work/home" "$work/sandbox" "$work/state"
expect_fail 'shares: /run is refused' parse_shares /run "$work/home" "$work/sandbox" "$work/state"
expect_fail 'shares: /tmp is refused' parse_shares /tmp "$work/home" "$work/sandbox" "$work/state"
expect_fail 'shares: ancestor of a masked root is refused' parse_shares /var "$work/home" "$work/sandbox" "$work/state"

# The wrapper declares these three readonly, so a `local` of the same name
# inside the function fails at runtime. Sourcing alone cannot show that: the
# variable has to exist as a readonly global, as it does in the built wrapper.
check 'shares: no clash with the wrapper readonly globals' '' "$(
	readonly host_home="$work/home" sandbox_home="$work/sandbox" freebuff_state="$work/state"
	parse_shares "$work/a" "$host_home" "$sandbox_home" "$freebuff_state" 2>&1 >/dev/null
)"

# The wrapper's static invariants. These are text in the shipped script and
# filter, so they can be checked here; only their behaviour needs a host
# (scripts/check-sandbox.sh).
for var in \
	SSH_AUTH_SOCK GPG_AGENT_INFO DBUS_SESSION_BUS_ADDRESS WAYLAND_DISPLAY \
	DISPLAY XAUTHORITY HYPRLAND_INSTANCE_SIGNATURE XDG_SESSION_ID; do
	expect_pass "wrapper: unsets $var" grep -q -- "$var" modules/agents/freebuff-box.sh
done
expect_pass 'wrapper: installs the seccomp filter' grep -q -- '--seccomp 9' modules/agents/freebuff-box.sh
expect_fail 'wrapper: no --new-session argument' grep -qE '^[[:space:]]*--new-session([[:space:]]|$)' modules/agents/freebuff-box.sh

for syscall in fsopen fsconfig fsmount fspick open_tree move_mount mount_setattr; do
	expect_pass "seccomp: denies $syscall" grep -q "\"$syscall\"" modules/agents/seccomp-filter.c
done
expect_pass 'seccomp: denies TIOCSTI ioctl' grep -q 'TIOCSTI' modules/agents/seccomp-filter.c

echo "== $passed passed, $failed failed =="
[ "$failed" -eq 0 ]
