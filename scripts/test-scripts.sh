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

# shellcheck source=modules/music/scripts/music-common.sh
. modules/music/scripts/music-common.sh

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
check 'music-retag: help lists dry-run' '1' "$(bash modules/music/scripts/music-retag.sh --help | grep -c -- '-n, --dry-run, --list' || true)"
check 'music-retag: rejects extra arguments' '2' "$(
	bash modules/music/scripts/music-retag.sh a b >/dev/null 2>&1
	echo $?
)"

# A single-file Nix interpolation puts music-retag.sh alone in the store, where
# it cannot source music-common.sh from its own directory; the wrappers must
# exec a directory copy that holds both.
expect_pass 'music-retag wrapper execs the scripts directory' grep -qF "exec \"\${scriptsDir}/music-retag.sh\"" modules/music/default.nix
expect_pass 'music-fetch wrapper execs the scripts directory' grep -qF "exec \"\${scriptsDir}/music-fetch.sh\"" modules/music/default.nix
expect_pass 'music: blissify wrapper sets MPD_HOST default' grep -qF 'MPD_HOST:-127.0.0.1' modules/music/default.nix
expect_pass 'music: blissify wrapper sets MPD_PORT default' grep -qF 'MPD_PORT:-6600' modules/music/default.nix
expect_pass 'music: rmpc uses the wrapped blissify' grep -qF "\${blissifyCli}/bin/blissify" modules/music/default.nix

# shellcheck source=modules/desktop/scripts/screenshot-common.sh
. modules/desktop/scripts/screenshot-common.sh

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

# The clipboard clear is one wl-copy call that writes empty text, not
# `wl-copy --clear`: a null selection makes Noctalia's clipboard service
# restore the previous clipboard. It must not fail a capture when wl-copy
# reports an error; stub it so no compositor is needed. The stub logs the
# arguments and the number of bytes on stdin.
mkdir -p "$work/screenshot-bin"
cat >"$work/screenshot-bin/wl-copy" <<'STUB'
#!/usr/bin/env bash
printf '%s|%s\n' "$*" "$(wc -c | tr -d ' ')" >>"$SCREENSHOT_STUB_LOG"
exit "${WL_COPY_RC:-0}"
STUB
chmod +x "$work/screenshot-bin/wl-copy"
: >"$work/wl-copy.log"
SCREENSHOT_STUB_LOG="$work/wl-copy.log"
export SCREENSHOT_STUB_LOG
PATH="$work/screenshot-bin:$PATH"
export PATH
screenshot_clear_clipboard
check 'screenshot: clears the clipboard to empty text' '-t text/plain|0' "$(cat "$work/wl-copy.log")"
WL_COPY_RC=1
export WL_COPY_RC
expect_pass 'screenshot: clear failure is non-fatal' screenshot_clear_clipboard
unset WL_COPY_RC
for shot in screenshot-full.sh screenshot-region-body.sh screenshot-window.sh; do
	expect_pass "screenshot: $shot clears the clipboard first" grep -qF screenshot_clear_clipboard "modules/desktop/scripts/$shot"
done

# The region body must grab raw pixels while wayfreeze holds the frame, drop
# the overlay, and only then encode the PNG; otherwise the whole screen stays
# frozen for the compression. Keep the order checked statically because the
# script needs a compositor and wayfreeze to run.
region_body=modules/desktop/scripts/screenshot-region-body.sh
grim_line=$(sed -n '/grim -g .* -t ppm /=' "$region_body")
kill_line=$(sed -n '/kill .*WAYFREEZE_PID/=' "$region_body")
encode_line=$(sed -n '/pnmtopng -compression/=' "$region_body")
check 'screenshot-region: raw capture before unfreeze' '1' "$([ "$grim_line" -lt "$kill_line" ] && echo 1 || echo 0)"
check 'screenshot-region: unfreeze before PNG encode' '1' "$([ "$kill_line" -lt "$encode_line" ] && echo 1 || echo 0)"

# The window script must not let grimblast copy before the PNG is validated:
# grimblast copysave pipes grim into wl-copy, so a failed grab replaces the
# clipboard with an empty 0-byte image/png. Stub grimblast and wl-copy.
cat >"$work/screenshot-bin/grimblast" <<'STUB'
#!/usr/bin/env bash
if [ "${GRIMBLAST_FAIL:-0}" = 1 ]; then
	exit 1
fi
cp "$VALID_PNG" "$3"
STUB
cat >"$work/screenshot-bin/notify-send" <<'STUB'
#!/usr/bin/env bash
exit 0
STUB
chmod +x "$work/screenshot-bin/grimblast" "$work/screenshot-bin/notify-send"
VALID_PNG="$work/valid.png"
export VALID_PNG
mkdir -p "$work/window-home"
: >"$work/wl-copy.log"
win_rc=0
env HOME="$work/window-home" GRIMBLAST_FAIL=1 sh modules/desktop/scripts/screenshot-window.sh >/dev/null 2>&1 || win_rc=$?
check 'screenshot-window: failed capture exits 1' '1' "$win_rc"
check 'screenshot-window: failed capture leaves no image on the clipboard' '-t text/plain|0' "$(cat "$work/wl-copy.log")"
: >"$work/wl-copy.log"
win_rc=0
env HOME="$work/window-home" sh modules/desktop/scripts/screenshot-window.sh >/dev/null 2>&1 || win_rc=$?
check 'screenshot-window: valid capture exits 0' '0' "$win_rc"
check 'screenshot-window: valid capture clears the clipboard to empty text' '-t text/plain|0' "$(sed -n 1p "$work/wl-copy.log")"
png_bytes=$(wc -c <"$VALID_PNG" | tr -d ' ')
check 'screenshot-window: valid capture copies the PNG' "-t image/png|$png_bytes" "$(sed -n 2p "$work/wl-copy.log")"

# The address toggle goes through a networkd drop-in and re-runs itself with
# run0; stub ip, networkctl, id and run0 so the flow runs without root or a
# network. The drop-in path is redirected into $work.
mkdir -p "$work/ip-bin" "$work/ip-state"
cat >"$work/ip-bin/id" <<'STUB'
#!/usr/bin/env bash
echo 1000
STUB
cat >"$work/ip-bin/ip" <<'STUB'
#!/usr/bin/env bash
while read -r addr; do
	[ -n "$addr" ] || continue
	printf '2: enp34s0    inet %s scope global enp34s0\\       valid_lft forever preferred_lft forever\n' "$addr"
done <"$IP_STUB_STATE"
STUB
cat >"$work/ip-bin/networkctl" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$IP_STUB_NET_LOG"
if [ "${1:-}" = reconfigure ]; then
	sed -n 's/^Address=\([^[:space:]]*\)$/\1/p' "$IP_TOGGLE_DROPIN" |
		grep -v '^$' |
		grep -Fxv "${IP_STUB_REFUSE:-}" >"$IP_STUB_STATE" || true
	printf 'state=%s\n' "$(paste -sd, "$IP_STUB_STATE")" >>"$IP_STUB_NET_LOG"
fi
STUB
cat >"$work/ip-bin/run0" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$IP_STUB_RUN0_LOG"
if [ "${1#--setenv=}" != "$1" ]; then
	export "${1#--setenv=}"
	shift
fi
exec "$@"
STUB
chmod +x "$work/ip-bin/id" "$work/ip-bin/ip" "$work/ip-bin/networkctl" "$work/ip-bin/run0"
IP_STUB_STATE="$work/ip-state/addr"
IP_STUB_NET_LOG="$work/ip-state/networkctl.log"
IP_STUB_RUN0_LOG="$work/ip-state/run0.log"
IP_TOGGLE_DROPIN="$work/ip-state/10-enp34s0.network.d/99-ip-toggle.conf"
export IP_STUB_STATE IP_STUB_NET_LOG IP_STUB_RUN0_LOG IP_TOGGLE_DROPIN
: >"$IP_STUB_NET_LOG"
: >"$IP_STUB_RUN0_LOG"
printf '192.168.0.136/22\n' >"$IP_STUB_STATE"
ip_rc=0
ip_out=$(PATH="$work/ip-bin:$PATH" sh hosts/nixos/scripts/ip-toggle.sh 2>&1) || ip_rc=$?
check 'ip-toggle: 136 to 201 exits 0' '0' "$ip_rc"
check 'ip-toggle: reports the new address' 'enp34s0: 192.168.0.136/22 -> 192.168.0.201/22' "$ip_out"
check 'ip-toggle: link now has 201' '192.168.0.201/22' "$(cat "$IP_STUB_STATE")"
check 'ip-toggle: drop-in resets and sets the address' 'Address=|Address=192.168.0.201/22' "$(grep '^Address=' "$IP_TOGGLE_DROPIN" | paste -sd'|' -)"
check 'ip-toggle: drop-in is readable by networkd' '644' "$(stat -c '%a' "$IP_TOGGLE_DROPIN")"
check 'ip-toggle: drop-in directory is readable by networkd' '755' "$(stat -c '%a' "${IP_TOGGLE_DROPIN%/*}")"
check 'ip-toggle: adds 201 before dropping 136' \
	'reload|reconfigure enp34s0|state=192.168.0.136/22,192.168.0.201/22|reload|reconfigure enp34s0|state=192.168.0.201/22' \
	"$(paste -sd'|' - <"$IP_STUB_NET_LOG")"
expect_pass 'ip-toggle: elevates with run0' grep -qF -- '--setenv=IP_TOGGLE_ELEVATED=1' "$IP_STUB_RUN0_LOG"
ip_rc=0
ip_out=$(PATH="$work/ip-bin:$PATH" sh hosts/nixos/scripts/ip-toggle.sh 2>&1) || ip_rc=$?
check 'ip-toggle: 201 to 136 exits 0' '0' "$ip_rc"
check 'ip-toggle: reports the old address again' 'enp34s0: 192.168.0.201/22 -> 192.168.0.136/22' "$ip_out"
check 'ip-toggle: link back on 136' '192.168.0.136/22' "$(cat "$IP_STUB_STATE")"

# If networkd refuses the new address, the script must put the old address back
# rather than leave the link with no address. IP_TOGGLE_TRIES keeps the wait short.
printf '192.168.0.136/22\n' >"$IP_STUB_STATE"
: >"$IP_STUB_NET_LOG"
ip_rc=0
ip_out=$(PATH="$work/ip-bin:$PATH" IP_STUB_REFUSE=192.168.0.201/22 IP_TOGGLE_TRIES=3 sh hosts/nixos/scripts/ip-toggle.sh 2>&1) || ip_rc=$?
check 'ip-toggle: refused address exits 1' '1' "$ip_rc"
check 'ip-toggle: refused address keeps the old address' '192.168.0.136/22' "$(cat "$IP_STUB_STATE")"
check 'ip-toggle: refused address restores the old drop-in' 'Address=|Address=192.168.0.136/22' "$(grep '^Address=' "$IP_TOGGLE_DROPIN" | paste -sd'|' -)"
expect_pass 'ip-toggle: refused address is reported' grep -qF 'could not add 192.168.0.201/22' <<<"$ip_out"
expect_fail 'ip-toggle: never leaves the link without an address' grep -qx 'state=' "$IP_STUB_NET_LOG"

printf '10.0.0.5/24\n' >"$IP_STUB_STATE"
: >"$IP_STUB_NET_LOG"
ip_rc=0
ip_out=$(PATH="$work/ip-bin:$PATH" sh hosts/nixos/scripts/ip-toggle.sh 2>&1) || ip_rc=$?
check 'ip-toggle: unknown address exits 1' '1' "$ip_rc"
expect_pass 'ip-toggle: unknown address names both addresses' grep -qF '192.168.0.136/22' <<<"$ip_out"
check 'ip-toggle: unknown address leaves networkd alone' '' "$(cat "$IP_STUB_NET_LOG")"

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
expect_pass 'wrapper: starts the notification watcher' grep -q 'freebuff_notify_watch' modules/agents/freebuff-box.sh
expect_pass 'wrapper: sets the sandbox hostname' grep -q -- '--hostname' modules/agents/freebuff-box.sh
expect_pass 'wrapper: adds the sandbox hostname to hosts' grep -qF '127.0.0.2 %s' modules/agents/freebuff-box.sh
expect_pass 'wrapper: resolves the /etc/hosts symlink' grep -qF 'readlink -f /etc/hosts' modules/agents/freebuff-box.sh
expect_pass 'wrapper: binds the resolved hosts target' grep -qF -- "--ro-bind \"\${sandbox_hosts}\" \"\${hosts_target}\"" modules/agents/freebuff-box.sh
expect_fail 'wrapper: does not expose the host nscd socket' grep -qE 'for exposed in .*/run/nscd' modules/agents/freebuff-box.sh
expect_pass 'agents: splices the notification watcher' grep -q 'freebuff-notify.sh' modules/agents/freebuff.nix

# The notification watcher (modules/agents/freebuff-notify.sh): its line match
# and a stub-driven run. Only new lines of this sandbox's hostname may notify.
# shellcheck source=modules/agents/freebuff-notify.sh
. modules/agents/freebuff-notify.sh

finish_line='{"level":"DEBUG","timestamp":"2026-12-22T18:38:31.742Z","pid":2,"hostname":"freebuff-123","userId":"u","userEmail":"e","data":{"outputType":"lastMessage","messageCount":2},"msg":"Main prompt finished"}'
expect_pass 'notify: finished turn matches' freebuff_turn_finished "$finish_line" freebuff-123
expect_fail 'notify: other hostname does not match' freebuff_turn_finished "$finish_line" freebuff-124
expect_fail 'notify: another message does not match' freebuff_turn_finished '{"hostname":"freebuff-123","msg":"End agent base3 step 2"}' freebuff-123
expect_fail 'notify: escaped text in data does not match' freebuff_turn_finished '{"hostname":"freebuff-123","data":{"text":"\"msg\":\"Main prompt finished\""},"msg":"other"}' freebuff-123

notify_work="$work/notify"
mkdir -p "$notify_work/bin" "$notify_work/state/projects/demo/chats/old" "$notify_work/state/projects/demo/chats/new"
cat >"$notify_work/bin/notify-send" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$NOTIFY_STUB_LOG"
STUB
chmod +x "$notify_work/bin/notify-send"
old_log="$notify_work/state/projects/demo/chats/old/log.jsonl"
printf '%s\n' "$finish_line" >"$old_log"
notify_count() {
	if [ -f "$notify_work/log" ]; then
		wc -l <"$notify_work/log" | tr -d ' '
	else
		echo 0
	fi
}

sleep 30 &
notify_root=$!
NOTIFY_STUB_LOG="$notify_work/log" PATH="$notify_work/bin:$PATH" FREEBUFF_NOTIFY_INTERVAL=0.05 \
	freebuff_notify_watch "$notify_root" "$notify_work/state" demo freebuff-123 &
notify_watcher=$!
# Let the watcher snapshot the existing log before appending anything.
sleep 0.2
printf '%s\n' '{"hostname":"freebuff-123","msg":"[send-message] Sending message"}' >>"$old_log"
printf '%s\n' "${finish_line/freebuff-123/freebuff-999}" >>"$old_log"
sleep 0.2
check 'notify: nothing for other lines or hostnames' '0' "$(notify_count)"
# The pre-existing finished turn in old_log must not notify; the appended one
# must, and so must the first line of a chat log created after the start.
printf '%s\n' "$finish_line" >>"$old_log"
printf '%s\n' "$finish_line" >"$notify_work/state/projects/demo/chats/new/log.jsonl"
sleep 0.3
check 'notify: one notification per finished turn of this sandbox' '2' "$(notify_count)"
expect_pass 'notify: names the finished turn in the body' grep -qF 'Model finished generating' "$notify_work/log"
kill "$notify_root" 2>/dev/null || true
wait "$notify_root" 2>/dev/null || true
notify_gone=running
for _ in 1 2 3 4 5 6 7 8 9 10; do
	if ! kill -0 "$notify_watcher" 2>/dev/null; then
		notify_gone=gone
		break
	fi
	sleep 0.1
done
if [ "$notify_gone" != gone ]; then
	kill "$notify_watcher" 2>/dev/null || true
fi
wait "$notify_watcher" 2>/dev/null || true
check 'notify: watcher exits when the sandbox ends' 'gone' "$notify_gone"

for syscall in fsopen fsconfig fsmount fspick open_tree move_mount mount_setattr; do
	expect_pass "seccomp: denies $syscall" grep -q "\"$syscall\"" modules/agents/seccomp-filter.c
done
expect_pass 'seccomp: denies TIOCSTI ioctl' grep -q 'TIOCSTI' modules/agents/seccomp-filter.c

# Stub-driven flows for the music scripts: no beets database, network or audio
# files are needed. The stubs log every call and use a small state directory.
music_work="$work/music"
mkdir -p "$music_work/bin" "$music_work/home/Music" \
	"$music_work/home/.local/share/beets" "$music_work/config" \
	"$music_work/beets" "$music_work/downloads" "$music_work/state"
: >"$music_work/beets/config.yaml"
: >"$music_work/home/.local/share/beets/library.db"

cat >"$music_work/bin/yt-dlp" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
printf 'yt-dlp %s\n' "$*" >>"$MUSIC_STUB_LOG"
out=
prev=
for arg in "$@"; do
	if [ "$prev" = "--output" ]; then
		out=$arg
	fi
	prev=$arg
done
dir=$(dirname -- "$out")
mkdir -p "$dir"
if [ "${YT_DLP_FAIL:-0}" = 1 ]; then
	printf 'partial' >"$dir/New song [abc].opus.part"
	exit 1
fi
printf 'audio' >"$dir/New song [abc].opus"
STUB

cat >"$music_work/bin/beet" <<'STUB'
#!/usr/bin/env bash
set -euo pipefail
printf '%s\n' "$*" >>"$MUSIC_STUB_LOG"
if [ "${1:-}" = "-c" ]; then
	shift 2
fi
cmd=${1:-}
case $cmd in
import)
	if [ "${BEET_IMPORT_FAIL:-0}" = 1 ]; then
		exit 1
	fi
	for last in "$@"; do :; done
	if [ -d "$last" ]; then
		rm -rf -- "$last"
	fi
	: >"$BEET_STUB_STATE/imported"
	exit 0
	;;
mbsync | modify)
	exit 0
	;;
ls)
	shift
	fmt=$2
	shift 2
	query=${1:-}
	if [ "$query" = "id:notanumber" ]; then
		echo "beet: invalid query: $query" >&2
		exit 1
	fi
	if [ "$fmt" = '$id' ]; then
		if [ -z "$query" ]; then
			if [ -f "$BEET_STUB_STATE/imported" ]; then
				printf '1\n2\n4\n'
			else
				printf '1\n2\n'
			fi
		else
			printf '10\n'
		fi
	elif [ "$fmt" = "$(printf '$id\t$artist - $title')" ]; then
		if [ "$query" = "artist:foo" ]; then
			printf '10\tArtist - Song\n11\tOther - Thing\n'
		fi
	elif [ "$fmt" = "$(printf '$id\t$artist\t$title')" ]; then
		printf '10\tArtist\tSong\n'
	elif [ "$fmt" = "$(printf '$id\t$mb_trackid')" ]; then
		printf '10\tmbid-10\n'
	fi
	exit 0
	;;
esac
exit 0
STUB

cat >"$music_work/bin/blissify" <<'STUB'
#!/usr/bin/env bash
printf 'blissify %s\n' "$*" >>"$MUSIC_STUB_LOG"
STUB

chmod +x "$music_work/bin/"*

music_env=(
	HOME="$music_work/home"
	XDG_CONFIG_HOME="$music_work/config"
	XDG_MUSIC_DIR="$music_work/home/Music"
	BEETSDIR="$music_work/beets"
	XDG_DOWNLOAD_DIR="$music_work/downloads"
	PATH="$music_work/bin:$PATH"
	MUSIC_STUB_LOG="$music_work/log"
	BEET_STUB_STATE="$music_work/state"
)

music_reset() {
	rm -rf "$music_work/state" "$music_work/downloads/ytmusic"
	mkdir -p "$music_work/state" "$music_work/downloads/ytmusic"
	: >"$music_work/log"
}

check 'music-fetch: --help exits 0' '0' "$(
	env "${music_env[@]}" bash modules/music/scripts/music-fetch.sh --help >/dev/null 2>&1
	echo $?
)"
check 'music-fetch: no arguments exits 2' '2' "$(
	env "${music_env[@]}" bash modules/music/scripts/music-fetch.sh >/dev/null 2>&1
	echo $?
)"
check 'music-fetch: unknown option exits 2' '2' "$(
	env "${music_env[@]}" bash modules/music/scripts/music-fetch.sh --bogus >/dev/null 2>&1
	echo $?
)"

music_reset
printf 'old' >"$music_work/downloads/ytmusic/old.opus"
fetch_rc=0
env "${music_env[@]}" bash modules/music/scripts/music-fetch.sh 'https://example.com/song' >/dev/null 2>&1 || fetch_rc=$?
check 'music-fetch: import run exits 0' '0' "$fetch_rc"
expect_pass 'music-fetch: import uses its own run directory' grep -qE '^import .*ytmusic/run\.[A-Za-z0-9]+' "$music_work/log"
expect_pass 'music-fetch: yt-dlp writes to the run directory' grep -qE '^yt-dlp .*--output .*ytmusic/run\.' "$music_work/log"
check 'music-fetch: mbsync syncs only the new item' 'mbsync -M id:4' "$(grep '^mbsync ' "$music_work/log" || true)"
expect_pass 'music-fetch: old staging file stays' test -f "$music_work/downloads/ytmusic/old.opus"
check 'music-fetch: staging has no run directory left' '0' "$(find "$music_work/downloads/ytmusic" -maxdepth 1 -name 'run.*' | wc -l | tr -d ' ')"
expect_fail 'music-fetch: skips blissify without its database' grep -q '^blissify ' "$music_work/log"

mkdir -p "$music_work/config/bliss-rs"
: >"$music_work/config/bliss-rs/config.json"
: >"$music_work/config/bliss-rs/songs.db"
music_reset
fetch_rc=0
env "${music_env[@]}" bash modules/music/scripts/music-fetch.sh 'https://example.com/song' >/dev/null 2>&1 || fetch_rc=$?
check 'music-fetch: fetch with a blissify database exits 0' '0' "$fetch_rc"
check 'music-fetch: initialized database runs blissify update' 'blissify update' "$(grep '^blissify ' "$music_work/log" || true)"
rm -rf "$music_work/config/bliss-rs"

music_reset
printf 'old' >"$music_work/downloads/ytmusic/old.opus"
fail_rc=0
env "${music_env[@]}" YT_DLP_FAIL=1 bash modules/music/scripts/music-fetch.sh 'https://example.com/song' >/dev/null 2>&1 || fail_rc=$?
check 'music-fetch: failed download exits 1' '1' "$fail_rc"
expect_fail 'music-fetch: no import after a failed download' grep -q '^import ' "$music_work/log"
expect_pass 'music-fetch: old staging file survives a failed download' test -f "$music_work/downloads/ytmusic/old.opus"
check 'music-fetch: failed download leaves no run directory' '0' "$(find "$music_work/downloads/ytmusic" -maxdepth 1 -name 'run.*' | wc -l | tr -d ' ')"

music_reset
env "${music_env[@]}" bash modules/music/scripts/music-fetch.sh -n 'https://example.com/song' >/dev/null 2>&1
expect_pass 'music-fetch: -n leaves the file in staging' test -f "$music_work/downloads/ytmusic/New song [abc].opus"
expect_fail 'music-fetch: -n does not import' grep -q '^import ' "$music_work/log"

music_reset
retag_rc=0
retag_out=$(env "${music_env[@]}" bash modules/music/scripts/music-retag.sh 'id:notanumber' 2>&1) || retag_rc=$?
check 'music-retag: invalid query exits 1' '1' "$retag_rc"
expect_pass 'music-retag: invalid query is reported' grep -qF 'beet ls failed' <<<"$retag_out"
expect_fail 'music-retag: invalid query is not empty' grep -qF 'no items match' <<<"$retag_out"

music_reset
dry_out=$(env "${music_env[@]}" bash modules/music/scripts/music-retag.sh -n 'artist:foo' 2>&1)
expect_pass 'music-retag: dry-run query lists id and title' grep -qF $'10\tArtist - Song' <<<"$dry_out"
expect_pass 'music-retag: dry-run query prints the match count' grep -qF '2 item(s) match artist:foo' <<<"$dry_out"
expect_fail 'music-retag: dry-run query does not modify' grep -qE '^(import|modify|mbsync) ' "$music_work/log"

music_reset
retag_rc=0
retag_out=$(env "${music_env[@]}" bash modules/music/scripts/music-retag.sh 'id:10' 2>&1) || retag_rc=$?
check 'music-retag: retag run exits 0' '0' "$retag_rc"
expect_fail 'music-retag: never reimports library items' grep -qE '(^| )import ' "$music_work/log"
expect_pass 'music-retag: retag syncs the targeted item' grep -q '^mbsync -M id:10' "$music_work/log"
expect_pass 'music-retag: retag prints the summary' grep -qF 'still have no MusicBrainz ID' <<<"$retag_out"
expect_pass 'music-retag: retag backs up the library database' test -f "$music_work/home/.local/share/beets/library.db.pre-music-retag.bak"
expect_pass 'music-retag: backup is reported' grep -qF 'backed up library database' <<<"$retag_out"

rm -rf "$music_work/config/bliss-rs"
mkdir -p "$music_work/config/bliss-rs"
: >"$music_work/config/bliss-rs/config.json"
: >"$music_work/log"
env "${music_env[@]}" bash modules/music/scripts/blissify-sync.sh
check 'blissify-sync: config without songs.db initializes' "blissify init $music_work/home/Music" "$(grep '^blissify ' "$music_work/log" || true)"
: >"$music_work/config/bliss-rs/songs.db"
: >"$music_work/log"
env "${music_env[@]}" bash modules/music/scripts/blissify-sync.sh
check 'blissify-sync: existing config and db update' 'blissify update' "$(grep '^blissify ' "$music_work/log" || true)"

# The per-agent worktree helper, exercised in a throwaway repository.
aw_repo="$work/agent-worktree-repo"
mkdir -p "$aw_repo"
git -C "$aw_repo" init -q -b main
printf 'base\n' >"$aw_repo/file"
git -C "$aw_repo" add file
git -C "$aw_repo" -c user.name=Test -c user.email=test@example.com -c commit.gpgsign=false commit -q -m init
aw() {
	(cd "$aw_repo" && bash "$root/scripts/agent-worktree.sh" "$@")
}

new_out=$(aw new one 2>&1)
expect_pass 'worktree: new creates the worktree' test -d "$aw_repo/.worktrees/one"
check 'worktree: new uses branch agent/one' 'agent/one' "$(git -C "$aw_repo/.worktrees/one" rev-parse --abbrev-ref HEAD)"
check 'worktree: new starts from main' "$(git -C "$aw_repo" rev-parse main)" "$(git -C "$aw_repo/.worktrees/one" rev-parse HEAD)"
expect_pass 'worktree: new prints the path' grep -qF '.worktrees/one' <<<"$new_out"
expect_fail 'worktree: duplicate name is refused' aw new one
expect_fail 'worktree: invalid name is refused' aw new '../escape'
expect_pass 'worktree: list shows a clean worktree' grep -qE '^one[[:space:]]+agent/one[[:space:]]+clean$' <<<"$(aw list)"
printf 'changed\n' >>"$aw_repo/.worktrees/one/file"
expect_pass 'worktree: list shows modified state' grep -qE '^one[[:space:]]+agent/one[[:space:]]+modified$' <<<"$(aw list)"
expect_fail 'worktree: remove refuses uncommitted changes' aw remove one
expect_pass 'worktree: refused remove keeps the worktree' test -d "$aw_repo/.worktrees/one"
expect_pass 'worktree: remove --force discards the worktree' aw remove one --force
expect_fail 'worktree: remove --force leaves no worktree' test -e "$aw_repo/.worktrees/one"
expect_fail 'worktree: remove --force deletes the branch' git -C "$aw_repo" show-ref --verify --quiet refs/heads/agent/one

expect_pass 'worktree: new second worktree' aw new two
printf 'two\n' >>"$aw_repo/.worktrees/two/file"
git -C "$aw_repo/.worktrees/two" add file
git -C "$aw_repo/.worktrees/two" -c user.name=Test -c user.email=test@example.com -c commit.gpgsign=false commit -q -m change
expect_fail 'worktree: remove refuses an unmerged branch' aw remove two
git -C "$aw_repo" merge -q --no-edit agent/two
expect_pass 'worktree: remove accepts a clean merged worktree' aw remove two
expect_fail 'worktree: merged remove deletes the worktree' test -e "$aw_repo/.worktrees/two"
expect_fail 'worktree: merged remove deletes the branch' git -C "$aw_repo" show-ref --verify --quiet refs/heads/agent/two
expect_pass 'worktree: list reports none left' grep -q 'no agent worktrees' <<<"$(aw list)"

# The Proton VPN switcher: the wg-quick unit, id, run0, notify-send and the
# Noctalia dmenu picker are stubbed, so connect, switch, rollback and
# disconnect run without root or a tunnel. The config and state paths are
# redirected into $work.
vpn_work="$work/protonvpn"
mkdir -p "$vpn_work/bin" "$vpn_work/profiles" "$vpn_work/home"
cat >"$vpn_work/bin/id" <<'STUB'
#!/usr/bin/env bash
echo 1000
STUB
cat >"$vpn_work/bin/systemctl" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$VPN_STUB_LOG"
case ${1:-} in
is-active)
	[ "$(cat "$VPN_STUB_ACTIVE" 2>/dev/null || true)" = "${3:-}" ]
	;;
start)
	if [ -n "${VPN_FAIL_PROFILE:-}" ] && grep -qF -- "$VPN_FAIL_PROFILE" "$PROTONVPN_CONF"; then
		exit 1
	fi
	printf '%s\n' "${2:-}" >"$VPN_STUB_ACTIVE"
	;;
stop)
	rm -f -- "$VPN_STUB_ACTIVE"
	;;
esac
STUB
cat >"$vpn_work/bin/run0" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$VPN_STUB_RUN0_LOG"
if [ "${1#--setenv=}" != "$1" ]; then
	export "${1#--setenv=}"
	shift
fi
exec "$@"
STUB
cat >"$vpn_work/bin/notify-send" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$VPN_STUB_NOTIFY_LOG"
STUB
cat >"$vpn_work/bin/noctalia" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$VPN_STUB_DMENU_LOG"
cat >"$VPN_STUB_DMENU_IN"
if [ "${VPN_CANCEL:-0}" = 1 ]; then
	exit 1
fi
printf '%s\n' "${VPN_PICK:-}"
STUB
chmod +x "$vpn_work/bin/"*
printf '[Interface]\nPrivateKey = test-nl\n' >"$vpn_work/profiles/nl.conf"
printf '[Interface]\nPrivateKey = test-us\n' >"$vpn_work/profiles/us.conf"
vpn_env=(
	HOME="$vpn_work/home"
	PATH="$vpn_work/bin:$PATH"
	PROTONVPN_DIR="$vpn_work/profiles"
	PROTONVPN_CONF="$vpn_work/etc/proton.conf"
	PROTONVPN_ACTIVE="$vpn_work/connected"
	VPN_STUB_LOG="$vpn_work/systemctl.log"
	VPN_STUB_ACTIVE="$vpn_work/service"
	VPN_STUB_RUN0_LOG="$vpn_work/run0.log"
	VPN_STUB_NOTIFY_LOG="$vpn_work/notify.log"
	VPN_STUB_DMENU_LOG="$vpn_work/dmenu.log"
	VPN_STUB_DMENU_IN="$vpn_work/dmenu.in"
)
vpn() {
	env "${vpn_env[@]}" bash modules/apps/scripts/protonvpn.sh "$@"
}
vpn_logs_reset() {
	: >"$vpn_work/systemctl.log"
	: >"$vpn_work/run0.log"
	: >"$vpn_work/notify.log"
	: >"$vpn_work/dmenu.log"
	: >"$vpn_work/dmenu.in"
}
vpn_reset() {
	rm -rf "${vpn_work:?}/etc" "${vpn_work:?}/service" "${vpn_work:?}/connected"
	vpn_logs_reset
}

vpn_reset
check 'protonvpn: lists the profiles' $'nl\nus' "$(vpn list)"
mkdir -p "$vpn_work/empty-profiles"
check 'protonvpn: empty list' '' "$(env "${vpn_env[@]}" PROTONVPN_DIR="$vpn_work/empty-profiles" bash modules/apps/scripts/protonvpn.sh list)"

vpn_rc=0
vpn_out=$(vpn connect nl 2>&1) || vpn_rc=$?
check 'protonvpn: connect exits 0' '0' "$vpn_rc"
check 'protonvpn: connect copies the chosen profile' 'PrivateKey = test-nl' "$(sed -n 2p "$vpn_work/etc/proton.conf")"
check 'protonvpn: active config is private' '600' "$(stat -c '%a' "$vpn_work/etc/proton.conf")"
check 'protonvpn: connect marks the active profile' 'nl' "$(cat "$vpn_work/connected")"
check 'protonvpn: connect starts the unit' 'start wg-quick-proton' "$(grep '^start ' "$vpn_work/systemctl.log")"
expect_pass 'protonvpn: connect elevates with run0' grep -qF -- '--setenv=PROTONVPN_ELEVATED=1' "$vpn_work/run0.log"
expect_pass 'protonvpn: connect notifies success' grep -qF 'Connected to nl' "$vpn_work/notify.log"
expect_pass 'protonvpn: connect reports the profile' grep -qF 'connected to nl' <<<"$vpn_out"
check 'protonvpn: list marks the connected profile' $'disconnect\tStop the active Proton VPN tunnel\nnl\tconnected\nus' "$(vpn list)"
check 'protonvpn: status names the profile' 'protonvpn: connected to nl' "$(vpn status)"

vpn_logs_reset
vpn_rc=0
vpn_out=$(vpn connect nl 2>&1) || vpn_rc=$?
check 'protonvpn: connecting the active profile exits 0' '0' "$vpn_rc"
expect_fail 'protonvpn: active profile does not start or stop the unit' grep -qE '^(start|stop) ' "$vpn_work/systemctl.log"
check 'protonvpn: active profile does not elevate' '' "$(cat "$vpn_work/run0.log")"
expect_pass 'protonvpn: active profile notifies' grep -qF 'Already connected to nl' "$vpn_work/notify.log"

vpn_logs_reset
vpn_rc=0
vpn connect us >/dev/null 2>&1 || vpn_rc=$?
check 'protonvpn: switch exits 0' '0' "$vpn_rc"
check 'protonvpn: switch copies the new profile' 'PrivateKey = test-us' "$(sed -n 2p "$vpn_work/etc/proton.conf")"
check 'protonvpn: switch updates the marker' 'us' "$(cat "$vpn_work/connected")"
check 'protonvpn: switch stops before it starts' 'stop wg-quick-proton|start wg-quick-proton' "$(grep -E '^(start|stop) ' "$vpn_work/systemctl.log" | paste -sd'|' -)"

vpn_reset
vpn connect nl >/dev/null 2>&1
vpn_logs_reset
vpn_rc=0
vpn_out=$(env "${vpn_env[@]}" VPN_FAIL_PROFILE='test-us' bash modules/apps/scripts/protonvpn.sh connect us 2>&1) || vpn_rc=$?
check 'protonvpn: failed switch exits 1' '1' "$vpn_rc"
check 'protonvpn: failed switch restores the old config' 'PrivateKey = test-nl' "$(sed -n 2p "$vpn_work/etc/proton.conf")"
check 'protonvpn: failed switch restores the old marker' 'nl' "$(cat "$vpn_work/connected")"
check 'protonvpn: failed switch restores the old tunnel' 'wg-quick-proton' "$(cat "$vpn_work/service")"
check 'protonvpn: failed switch leaves no temp config' '0' "$(find "$vpn_work/etc" -name 'proton.conf.*' | wc -l | tr -d ' ')"
expect_pass 'protonvpn: failed switch is reported' grep -qF 'could not start wg-quick-proton with profile us' <<<"$vpn_out"
expect_pass 'protonvpn: failed switch notifies' grep -qF 'Could not connect to us' "$vpn_work/notify.log"

vpn_logs_reset
vpn_rc=0
vpn_out=$(vpn disconnect 2>&1) || vpn_rc=$?
check 'protonvpn: disconnect exits 0' '0' "$vpn_rc"
check 'protonvpn: disconnect reports stopped' 'protonvpn: disconnected' "$vpn_out"
expect_fail 'protonvpn: disconnect removes the marker' test -e "$vpn_work/connected"
expect_fail 'protonvpn: disconnect stops the unit' test -e "$vpn_work/service"
expect_pass 'protonvpn: disconnect notifies' grep -qF 'Disconnected' "$vpn_work/notify.log"

vpn_logs_reset
vpn_rc=0
vpn_out=$(vpn disconnect 2>&1) || vpn_rc=$?
check 'protonvpn: disconnect when inactive exits 0' '0' "$vpn_rc"
check 'protonvpn: disconnect when inactive says so' 'protonvpn: not connected' "$vpn_out"
check 'protonvpn: inactive disconnect does not elevate' '' "$(cat "$vpn_work/run0.log")"
expect_pass 'protonvpn: inactive disconnect notifies' grep -qF 'Not connected' "$vpn_work/notify.log"

vpn_logs_reset
vpn_rc=0
vpn_out=$(vpn connect missing 2>&1) || vpn_rc=$?
check 'protonvpn: unknown profile exits 1' '1' "$vpn_rc"
expect_pass 'protonvpn: unknown profile is reported' grep -qF 'no profile missing' <<<"$vpn_out"
check 'protonvpn: unknown profile does not elevate' '' "$(cat "$vpn_work/run0.log")"
vpn_rc=0
vpn_out=$(vpn connect '../evil' 2>&1) || vpn_rc=$?
check 'protonvpn: path traversal profile exits 1' '1' "$vpn_rc"

vpn_reset
vpn_rc=0
env "${vpn_env[@]}" VPN_PICK=nl bash modules/apps/scripts/protonvpn.sh switch >/dev/null 2>&1 || vpn_rc=$?
check 'protonvpn: picker connects the selection' '0' "$vpn_rc"
check 'protonvpn: picker connects the chosen profile' 'PrivateKey = test-nl' "$(sed -n 2p "$vpn_work/etc/proton.conf")"
check 'protonvpn: picker lists profiles' $'nl\nus' "$(cat "$vpn_work/dmenu.in")"
expect_pass 'protonvpn: picker asks for a Proton VPN profile' grep -qF 'Proton VPN' "$vpn_work/dmenu.log"
vpn_logs_reset
vpn_rc=0
env "${vpn_env[@]}" VPN_PICK=$'disconnect\tStop the active Proton VPN tunnel' bash modules/apps/scripts/protonvpn.sh switch >/dev/null 2>&1 || vpn_rc=$?
check 'protonvpn: picker disconnect exits 0' '0' "$vpn_rc"
expect_fail 'protonvpn: picker disconnect stops the unit' test -e "$vpn_work/service"
expect_pass 'protonvpn: picker lists disconnect while active' grep -qF 'disconnect' "$vpn_work/dmenu.in"

vpn_reset
vpn_rc=0
env "${vpn_env[@]}" VPN_CANCEL=1 bash modules/apps/scripts/protonvpn.sh switch >/dev/null 2>&1 || vpn_rc=$?
check 'protonvpn: cancelled picker exits 0' '0' "$vpn_rc"
check 'protonvpn: cancelled picker does not elevate' '' "$(cat "$vpn_work/run0.log")"
expect_fail 'protonvpn: cancelled picker leaves no marker' test -e "$vpn_work/connected"

vpn_logs_reset
vpn_rc=0
vpn_out=$(env "${vpn_env[@]}" PROTONVPN_DIR="$vpn_work/empty-profiles" bash modules/apps/scripts/protonvpn.sh switch 2>&1) || vpn_rc=$?
check 'protonvpn: picker without profiles exits 1' '1' "$vpn_rc"
expect_pass 'protonvpn: picker without profiles names the directory' grep -qF "$vpn_work/empty-profiles" <<<"$vpn_out"
expect_fail 'protonvpn: picker without profiles does not open the launcher' grep -q dmenu "$vpn_work/dmenu.log"

# player-shift.sh: `playerctl -l` also lists playerctld itself, so the script
# must not count it as a player and must name the player playerctld chose, not
# the first entry of the list. Stub playerctl, playerctld and notify-send.
player_work="$work/player-shift"
mkdir -p "$player_work/bin" "$player_work/run"
cat >"$player_work/bin/playerctl" <<'STUB'
#!/usr/bin/env bash
case ${1:-} in
-l)
	cat "$PLAYER_STUB_LIST"
	;;
-p)
	printf 'art:%s\n' "$2"
	;;
--player=playerctld)
	cat "$PLAYER_STUB_ACTIVE"
	;;
esac
STUB
cat >"$player_work/bin/playerctld" <<'STUB'
#!/usr/bin/env bash
if [ -e "$PLAYER_STUB_DOWN" ]; then
	exit 1
fi
printf '%s\n' "$PLAYER_STUB_NEXT" >"$PLAYER_STUB_ACTIVE"
STUB
cat >"$player_work/bin/systemctl" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$PLAYER_STUB_LOG"
if [ "${1:-}" = --user ] && [ "${2:-}" = start ]; then
	rm -f "$PLAYER_STUB_DOWN"
fi
STUB
cat >"$player_work/bin/notify-send" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$PLAYER_STUB_LOG"
STUB
chmod +x "$player_work/bin/"*
PLAYER_STUB_LIST="$player_work/players"
PLAYER_STUB_ACTIVE="$player_work/active"
PLAYER_STUB_DOWN="$player_work/down"
PLAYER_STUB_NEXT=spotify
PLAYER_STUB_LOG="$player_work/log"
player_env=(
	XDG_RUNTIME_DIR="$player_work/run"
	PATH="$player_work/bin:$PATH"
	PLAYER_STUB_LIST="$PLAYER_STUB_LIST"
	PLAYER_STUB_ACTIVE="$PLAYER_STUB_ACTIVE"
	PLAYER_STUB_DOWN="$PLAYER_STUB_DOWN"
	PLAYER_STUB_NEXT="$PLAYER_STUB_NEXT"
	PLAYER_STUB_LOG="$PLAYER_STUB_LOG"
)
player_reset() {
	: >"$PLAYER_STUB_LOG"
	rm -f "$PLAYER_STUB_ACTIVE" "$PLAYER_STUB_DOWN" "$player_work/run/player-shift.notification-id"
}
player_shift() {
	env "${player_env[@]}" bash modules/desktop/scripts/player-shift.sh "$@"
}

player_reset
printf 'playerctld\n' >"$PLAYER_STUB_LIST"
player_rc=0
player_shift shift >/dev/null 2>&1 || player_rc=$?
check 'player-shift: only playerctld counts as no players' '0' "$player_rc"
expect_pass 'player-shift: reports no players' grep -qF 'No media players are running' "$PLAYER_STUB_LOG"

player_reset
printf 'mpd\nplayerctld\n' >"$PLAYER_STUB_LIST"
player_shift shift >/dev/null 2>&1
expect_pass 'player-shift: one real player ignores playerctld' grep -qF 'Only one player: mpd' "$PLAYER_STUB_LOG"
expect_pass 'player-shift: one real player uses its cover art' grep -qF 'image-path:art:mpd' "$PLAYER_STUB_LOG"

player_reset
printf 'mpd\nplayerctld\nspotify\n' >"$PLAYER_STUB_LIST"
player_shift shift >/dev/null 2>&1
expect_pass 'player-shift: names the active player from playerctld' grep -qF 'Now controlling spotify (2 players)' "$PLAYER_STUB_LOG"
expect_pass 'player-shift: uses the active player cover art' grep -qF 'image-path:art:spotify' "$PLAYER_STUB_LOG"
expect_fail 'player-shift: does not name the first listed player' grep -qF 'Now controlling mpd' "$PLAYER_STUB_LOG"

player_reset
printf 'mpd\nspotify\n' >"$PLAYER_STUB_LIST"
: >"$PLAYER_STUB_DOWN"
player_rc=0
player_shift shift >/dev/null 2>&1 || player_rc=$?
check 'player-shift: starts a stopped playerctld and retries' '0' "$player_rc"
expect_pass 'player-shift: start goes through the user unit' grep -qF -- '--user start playerctld.service' "$PLAYER_STUB_LOG"
expect_pass 'player-shift: retry shifts after start' grep -qF 'Now controlling spotify' "$PLAYER_STUB_LOG"

# gammarelay.sh: start wl-gammarelay-rs only when a key changes something, and
# stop it when brightness is back at 100% with temperature at 6500 K. Stub
# setsid, the daemon, busctl and pkill so no compositor or D-Bus is needed.
gamma_work="$work/gammarelay"
mkdir -p "$gamma_work/bin" "$gamma_work/run" "$gamma_work/state"
cat >"$gamma_work/bin/setsid" <<'STUB'
#!/usr/bin/env bash
exec "$@"
STUB
cat >"$gamma_work/bin/wl-gammarelay-rs" <<'STUB'
#!/usr/bin/env bash
printf 'start\n' >>"$GAMMA_STUB_LOG"
: >"$GAMMA_STUB_STATE/running"
STUB
cat >"$gamma_work/bin/busctl" <<'STUB'
#!/usr/bin/env bash
state=$GAMMA_STUB_STATE
[ -e "$state/running" ] || exit 1
if [ "${3:-}" = get-property ]; then
	case ${7:-} in
	Brightness) printf 'd %s\n' "$(cat "$state/brightness")" ;;
	Temperature) printf 'q %s\n' "$(cat "$state/temperature")" ;;
	esac
	exit 0
fi
if [ "${3:-}" = call ]; then
	case ${7:-} in
	UpdateBrightness)
		awk -v b="$(cat "$state/brightness")" -v d="$9" 'BEGIN { b += d; if (b > 1) b = 1; if (b < 0) b = 0; printf "%.10g\n", b }' >"$state/brightness"
		;;
	UpdateTemperature)
		awk -v t="$(cat "$state/temperature")" -v d="$9" 'BEGIN { t += d; printf "%d\n", t }' >"$state/temperature"
		;;
	esac
	exit 0
fi
exit 1
STUB
cat >"$gamma_work/bin/pkill" <<'STUB'
#!/usr/bin/env bash
printf 'pkill %s\n' "$*" >>"$GAMMA_STUB_LOG"
rm -f "$GAMMA_STUB_STATE/running"
STUB
cat >"$gamma_work/bin/notify-send" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$GAMMA_STUB_NOTIFY"
printf '1\n'
STUB
chmod +x "$gamma_work/bin/"*
GAMMA_STUB_STATE="$gamma_work/state"
GAMMA_STUB_LOG="$gamma_work/log"
GAMMA_STUB_NOTIFY="$gamma_work/notify"
gamma_env=(
	XDG_RUNTIME_DIR="$gamma_work/run"
	PATH="$gamma_work/bin:$PATH"
	GAMMA_STUB_STATE="$GAMMA_STUB_STATE"
	GAMMA_STUB_LOG="$GAMMA_STUB_LOG"
	GAMMA_STUB_NOTIFY="$GAMMA_STUB_NOTIFY"
)
gamma() {
	env "${gamma_env[@]}" bash modules/desktop/scripts/gammarelay.sh "$@"
}
gamma_reset() {
	rm -f "$gamma_work/state/running" "$gamma_work/run/gammarelay.notification-id"
	printf '1\n' >"$gamma_work/state/brightness"
	printf '6500\n' >"$gamma_work/state/temperature"
	: >"$gamma_work/log"
	: >"$gamma_work/notify"
}

gamma_reset
gamma bright >/dev/null 2>&1
check 'gammarelay: bright at 100% starts nothing' '' "$(cat "$GAMMA_STUB_LOG")"
check 'gammarelay: bright at 100% leaves the daemon stopped' '1' "$(cat "$gamma_work/state/brightness")"
expect_pass 'gammarelay: bright at 100% still shows the indicator' grep -qF 'Brightness 100% · 6500 K' "$gamma_work/notify"

gamma_reset
gamma dim >/dev/null 2>&1
check 'gammarelay: dim starts the daemon' 'start' "$(cat "$GAMMA_STUB_LOG")"
check 'gammarelay: dim lowers brightness' '0.98' "$(cat "$gamma_work/state/brightness")"
expect_pass 'gammarelay: dim keeps the daemon running' test -e "$gamma_work/state/running"
expect_pass 'gammarelay: indicator shows brightness and temperature' grep -qF 'Brightness 98% · 6500 K' "$gamma_work/notify"
gamma bright >/dev/null 2>&1
check 'gammarelay: bright back to max stops the daemon' '1' "$(grep -c '^pkill' "$GAMMA_STUB_LOG")"
check 'gammarelay: brightness is back at 100%' '1' "$(cat "$gamma_work/state/brightness")"
expect_fail 'gammarelay: daemon is stopped at max' test -e "$gamma_work/state/running"
expect_pass 'gammarelay: second press replaces the notification' grep -qF -- '-r 1' "$gamma_work/notify"

gamma_reset
gamma cooler >/dev/null 2>&1
check 'gammarelay: cooler at 6500 starts nothing' '' "$(cat "$GAMMA_STUB_LOG")"
check 'gammarelay: cooler at 6500 keeps temperature' '6500' "$(cat "$gamma_work/state/temperature")"
expect_pass 'gammarelay: cooler at 6500 shows the indicator' grep -qF 'Brightness 100% · 6500 K' "$gamma_work/notify"

gamma_reset
gamma dim >/dev/null 2>&1
gamma cooler >/dev/null 2>&1
check 'gammarelay: cooler at 6500 keeps a dimmed temperature' '6500' "$(cat "$gamma_work/state/temperature")"
expect_pass 'gammarelay: cooler at 6500 keeps the dimmed daemon' test -e "$gamma_work/state/running"
expect_pass 'gammarelay: cooler indicator keeps brightness and cap' grep -qF 'Brightness 98% · 6500 K' "$gamma_work/notify"

gamma_reset
gamma warmer >/dev/null 2>&1
check 'gammarelay: warmer starts the daemon' '1' "$(grep -c '^start' "$GAMMA_STUB_LOG")"
check 'gammarelay: warmer lowers temperature' '6400' "$(cat "$gamma_work/state/temperature")"
expect_pass 'gammarelay: changed temperature keeps the daemon running' test -e "$gamma_work/state/running"
expect_pass 'gammarelay: indicator shows the warmer temperature' grep -qF 'Brightness 100% · 6400 K' "$gamma_work/notify"
gamma bright >/dev/null 2>&1
expect_pass 'gammarelay: bright with changed temperature keeps the daemon' test -e "$gamma_work/state/running"
gamma cooler >/dev/null 2>&1
check 'gammarelay: cooling back to 6500 at 100% stops the daemon' '1' "$(grep -c '^pkill' "$GAMMA_STUB_LOG")"
expect_fail 'gammarelay: daemon is stopped at default colour' test -e "$gamma_work/state/running"

gamma_reset
gamma_rc=0
gamma bogus >/dev/null 2>&1 || gamma_rc=$?
check 'gammarelay: invalid action exits 2' '2' "$gamma_rc"

echo "== $passed passed, $failed failed =="
[ "$failed" -eq 0 ]
