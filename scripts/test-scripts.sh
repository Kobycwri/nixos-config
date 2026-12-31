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
# `wl-copy --clear`: a null selection lets a clipboard history restore the
# previous clipboard. It must not fail a capture when wl-copy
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
# fuzzel picker are stubbed, so connect, switch, rollback and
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
cat >"$vpn_work/bin/fuzzel" <<'STUB'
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
expect_pass 'protonvpn: picker shows the profile column' grep -qF -- '--with-nth=1' "$vpn_work/dmenu.log"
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
	rm -f "$gamma_work/state/running" "$gamma_work/run/osd.notification-id"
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
expect_pass 'gammarelay: full brightness sets a full bar' grep -qF -- '-h int:value:100' "$gamma_work/notify"
expect_pass 'gammarelay: indicator uses the OSD app name' grep -qF -- '-a OSD' "$gamma_work/notify"

gamma_reset
gamma dim >/dev/null 2>&1
check 'gammarelay: dim starts the daemon' 'start' "$(cat "$GAMMA_STUB_LOG")"
check 'gammarelay: dim lowers brightness' '0.98' "$(cat "$gamma_work/state/brightness")"
expect_pass 'gammarelay: dim keeps the daemon running' test -e "$gamma_work/state/running"
expect_pass 'gammarelay: indicator shows brightness and temperature' grep -qF 'Brightness 98% · 6500 K' "$gamma_work/notify"
expect_pass 'gammarelay: indicator sets the brightness bar' grep -qF -- '-h int:value:98' "$gamma_work/notify"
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

# clipboard-history.sh: cliphist list in fuzzel, pick by index and decode;
# image entries keep their MIME type. Stub cliphist, fuzzel and wl-copy.
clip_work="$work/clipboard-history"
mkdir -p "$clip_work/bin" "$clip_work/state"
cat >"$clip_work/bin/cliphist" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$CLIP_STUB_LOG"
case ${1:-} in
list) cat "$CLIP_STUB_LIST" ;;
decode) cat "$CLIP_STUB_DATA/data-$2" ;;
esac
STUB
cat >"$clip_work/bin/fuzzel" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$CLIP_STUB_LOG"
cat >"$CLIP_STUB_DMENU_IN"
[ "${CLIP_CANCEL:-0}" = 1 ] && exit 1
[ -n "${CLIP_PICK:-}" ] && printf '%s\n' "$CLIP_PICK"
exit 0
STUB
cat >"$clip_work/bin/wl-copy" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$CLIP_STUB_COPY_LOG"
cat >"$CLIP_STUB_COPIED"
STUB
chmod +x "$clip_work/bin/"*
printf 'hello world\n' >"$clip_work/state/data-1"
printf 'PNGDATA\n' >"$clip_work/state/data-2"
printf 'JPEGDATA\n' >"$clip_work/state/data-3"
printf '1\thello world\n2\t[[ binary data 7 bytes png 800x600 ]]\n3\t[[ binary data 8 bytes jpeg 1024x768 ]]\n' >"$clip_work/state/list"
: >"$clip_work/state/empty"
clip_env=(
	PATH="$clip_work/bin:$PATH"
	CLIP_STUB_LOG="$clip_work/state/log"
	CLIP_STUB_COPY_LOG="$clip_work/state/copy.log"
	CLIP_STUB_DMENU_IN="$clip_work/state/dmenu.in"
	CLIP_STUB_COPIED="$clip_work/state/copied"
	CLIP_STUB_LIST="$clip_work/state/list"
	CLIP_STUB_DATA="$clip_work/state"
)
clip_reset() {
	: >"$clip_work/state/log"
	: >"$clip_work/state/copy.log"
	: >"$clip_work/state/dmenu.in"
	: >"$clip_work/state/copied"
}
clip_pick() {
	env "${clip_env[@]}" CLIP_PICK="$1" bash modules/desktop/scripts/clipboard-history.sh
}
clip_reset
clip_rc=0
clip_pick 0 >/dev/null 2>&1 || clip_rc=$?
check 'clipboard-history: text pick exits 0' '0' "$clip_rc"
check 'clipboard-history: text pick decodes its id' 'decode 1' "$(grep '^decode ' "$clip_work/state/log")"
check 'clipboard-history: text pick copies plain text' 'hello world' "$(cat "$clip_work/state/copied")"
check 'clipboard-history: text pick sets no image type' '' "$(tr -d '\n' <"$clip_work/state/copy.log")"
expect_pass 'clipboard-history: picker hides the id column' grep -qF -- '--with-nth=2' "$clip_work/state/log"
expect_pass 'clipboard-history: picker returns the input index' grep -qF -- '--index' "$clip_work/state/log"
check 'clipboard-history: picker lists every entry' $'1\thello world\n2\t[[ binary data 7 bytes png 800x600 ]]\n3\t[[ binary data 8 bytes jpeg 1024x768 ]]' "$(cat "$clip_work/state/dmenu.in")"
clip_reset
clip_pick 1 >/dev/null 2>&1
check 'clipboard-history: png pick decodes its id' 'decode 2' "$(grep '^decode ' "$clip_work/state/log")"
check 'clipboard-history: png pick sets the png type' '--type image/png' "$(cat "$clip_work/state/copy.log")"
check 'clipboard-history: png pick copies the image bytes' 'PNGDATA' "$(cat "$clip_work/state/copied")"
clip_reset
clip_pick 2 >/dev/null 2>&1
check 'clipboard-history: jpeg pick sets the jpeg type' '--type image/jpeg' "$(cat "$clip_work/state/copy.log")"
check 'clipboard-history: jpeg pick copies the image bytes' 'JPEGDATA' "$(cat "$clip_work/state/copied")"
clip_reset
clip_rc=0
env "${clip_env[@]}" CLIP_CANCEL=1 bash modules/desktop/scripts/clipboard-history.sh >/dev/null 2>&1 || clip_rc=$?
check 'clipboard-history: cancelled picker exits 0' '0' "$clip_rc"
expect_fail 'clipboard-history: cancelled picker decodes nothing' grep -q '^decode ' "$clip_work/state/log"
check 'clipboard-history: cancelled picker copies nothing' '' "$(cat "$clip_work/state/copy.log")"
clip_reset
clip_rc=0
env "${clip_env[@]}" CLIP_STUB_LIST="$clip_work/state/empty" bash modules/desktop/scripts/clipboard-history.sh >/dev/null 2>&1 || clip_rc=$?
check 'clipboard-history: empty history exits 0' '0' "$clip_rc"
check 'clipboard-history: empty history skips the picker' 'list' "$(cat "$clip_work/state/log")"

# power-menu.sh: fuzzel picks one action; stub the launcher, lock, logind and
# Hyprland commands so no session or system bus is needed.
power_work="$work/power-menu"
mkdir -p "$power_work/bin"
cat >"$power_work/bin/fuzzel" <<'STUB'
#!/usr/bin/env bash
printf 'fuzzel %s\n' "$*" >>"$POWER_STUB_LOG"
cat >"$POWER_STUB_DMENU_IN"
[ "${POWER_CANCEL:-0}" = 1 ] && exit 1
printf '%s\n' "${POWER_PICK:-}"
STUB
cat >"$power_work/bin/systemctl" <<'STUB'
#!/usr/bin/env bash
printf 'systemctl %s\n' "$*" >>"$POWER_STUB_LOG"
STUB
cat >"$power_work/bin/hyprctl" <<'STUB'
#!/usr/bin/env bash
printf 'hyprctl %s\n' "$*" >>"$POWER_STUB_LOG"
STUB
cat >"$power_work/bin/pidof" <<'STUB'
#!/usr/bin/env bash
printf 'pidof %s\n' "$*" >>"$POWER_STUB_LOG"
[ "${POWER_LOCK_RUNNING:-0}" = 1 ]
STUB
cat >"$power_work/bin/hyprlock" <<'STUB'
#!/usr/bin/env bash
printf 'hyprlock %s\n' "$*" >>"$POWER_STUB_LOG"
STUB
chmod +x "$power_work/bin/"*
power_env=(
	PATH="$power_work/bin:$PATH"
	POWER_STUB_LOG="$power_work/log"
	POWER_STUB_DMENU_IN="$power_work/dmenu.in"
)
power_reset() {
	: >"$power_work/log"
	: >"$power_work/dmenu.in"
}
power_pick() {
	env "${power_env[@]}" POWER_PICK="$1" bash modules/desktop/scripts/power-menu.sh
}
power_reset
power_rc=0
power_pick 'Lock screen' >/dev/null 2>&1 || power_rc=$?
check 'power-menu: lock exits 0' '0' "$power_rc"
check 'power-menu: lock starts hyprlock' 'hyprlock --grace 3' "$(grep '^hyprlock ' "$power_work/log")"
expect_fail 'power-menu: lock does not run another action' grep -qE '^(systemctl|hyprctl) ' "$power_work/log"
check 'power-menu: picker lists every action' $'Lock screen\nSuspend\nLog out\nReboot\nPower off' "$(cat "$power_work/dmenu.in")"
expect_pass 'power-menu: picker asks for a session action' grep -qF 'Session ' "$power_work/log"
power_reset
power_rc=0
env "${power_env[@]}" POWER_LOCK_RUNNING=1 POWER_PICK='Lock screen' bash modules/desktop/scripts/power-menu.sh >/dev/null 2>&1 || power_rc=$?
check 'power-menu: running lock exits 0' '0' "$power_rc"
check 'power-menu: a running hyprlock is not duplicated' 'pidof hyprlock' "$(grep -v '^fuzzel ' "$power_work/log")"
for pair in 'Suspend|systemctl suspend' 'Log out|hyprctl dispatch exit' 'Reboot|systemctl reboot' 'Power off|systemctl poweroff'; do
	power_reset
	power_pick "${pair%%|*}" >/dev/null 2>&1
	check "power-menu: ${pair%%|*}" "${pair#*|}" "$(grep -v '^fuzzel ' "$power_work/log")"
done
power_reset
power_rc=0
env "${power_env[@]}" POWER_CANCEL=1 bash modules/desktop/scripts/power-menu.sh >/dev/null 2>&1 || power_rc=$?
check 'power-menu: cancelled picker exits 0' '0' "$power_rc"
check 'power-menu: cancelled picker runs nothing' '' "$(grep -v '^fuzzel ' "$power_work/log")"

# now-playing.sh: follow MPD only, notify once per new playing track
# (pause/resume stays quiet, stop forgets the track, each toast replaces the
# previous one). Videos must not produce toasts.
np_work="$work/now-playing"
mkdir -p "$np_work/bin" "$np_work/run" "$np_work/state"
cat >"$np_work/bin/playerctl" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$NOW_STUB_LOG"
case " $* " in
*" position "*) cat "$NOW_STUB_POS" 2>/dev/null || true ;;
*) cat "$NOW_STUB_FOLLOW" ;;
esac
STUB
cat >"$np_work/bin/notify-send" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$NOW_STUB_NOTIFY"
n=$(($(cat "$NOW_STUB_COUNTER" 2>/dev/null || echo 0) + 1))
printf '%s\n' "$n" >"$NOW_STUB_COUNTER"
printf '%s\n' "$n"
STUB
cat >"$np_work/bin/pkill" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$NOW_STUB_SIGNAL"
STUB
chmod +x "$np_work/bin/"*
np_sep=$'\x1f'
np_cover1="$np_work/state/cover1.jpg"
np_cover2="$np_work/state/cover 2.jpg"
: >"$np_cover1"
: >"$np_cover2"
np_follow() {
	printf '%s%s%s%s%s%s%s%s%s%s%s%s%s\n' "$1" "$np_sep" "$2" "$np_sep" "$3" "$np_sep" "$4" "$np_sep" "$5" "$np_sep" "$6" "$np_sep" "$7"
}
{
	np_follow Playing Artist Album Song track1 "file://$np_cover1" 180000000
	np_follow Paused Artist Album Song track1 "file://$np_cover1" 180000000
	np_follow Playing Artist Album Song track1 "file://$np_cover1" 180000000
	np_follow Playing Artist Album Other track2 "file://$np_cover2" 180000000
	np_follow Stopped '' '' '' '' '' ''
	np_follow Playing Artist Album Song track1 "file://$np_cover1" 180000000
} >"$np_work/state/follow"
np_env=(
	XDG_RUNTIME_DIR="$np_work/run"
	PATH="$np_work/bin:$PATH"
	NOW_STUB_LOG="$np_work/state/log"
	NOW_STUB_NOTIFY="$np_work/state/notify"
	NOW_STUB_COUNTER="$np_work/state/counter"
	NOW_STUB_FOLLOW="$np_work/state/follow"
	NOW_STUB_POS="$np_work/state/pos"
	NOW_STUB_SIGNAL="$np_work/state/signal"
)
np_reset() {
	: >"$np_work/state/log"
	: >"$np_work/state/notify"
	: >"$np_work/state/signal"
	printf '30.0\n' >"$np_work/state/pos"
	rm -f "$np_work/state/counter" "$np_work/run/now-playing.notification-id" \
		"$np_work/run/now-playing/status" "$np_work/run/now-playing/artist" \
		"$np_work/run/now-playing/album" "$np_work/run/now-playing/title" \
		"$np_work/run/now-playing/art" "$np_work/run/now-playing/bar.json"
}
np_reset
np_rc=0
env "${np_env[@]}" bash modules/desktop/scripts/now-playing.sh >/dev/null 2>&1 || np_rc=$?
check 'now-playing: exits 0 at end of follow' '0' "$np_rc"
expect_pass 'now-playing: follows MPD metadata' grep -qF -- '--player=mpd --follow metadata --format' "$np_work/state/log"
check 'now-playing: pauses and replays do not repeat a toast' '3' "$(wc -l <"$np_work/state/notify" | tr -d ' ')"
expect_pass 'now-playing: first toast shows title, artist and album' grep -qF -- 'Song Artist — Album' "$np_work/state/notify"
expect_pass 'now-playing: toast uses the Now playing app name' grep -qF -- '-a Now playing' "$np_work/state/notify"
expect_pass 'now-playing: toast has a 3 s timeout' grep -qF -- '-t 3000' "$np_work/state/notify"
expect_pass 'now-playing: toast uses the cover icon' grep -qF -- "-i $np_cover1" "$np_work/state/notify"
check 'now-playing: first toast is not a replacement' '0' "$(sed -n 1p "$np_work/state/notify" | grep -c -- ' -r ' || true)"
check 'now-playing: second toast replaces the first' '1' "$(sed -n 2p "$np_work/state/notify" | grep -cF -- '-r 1 Other Artist — Album' || true)"
expect_pass 'now-playing: stop forgets the track for a replay' grep -qF -- '-r 2 Song Artist — Album' "$np_work/state/notify"
check 'now-playing: signals Waybar on every state update' '6' "$(wc -l <"$np_work/state/signal" | tr -d ' ')"
expect_pass 'now-playing: signal targets the wrapped Waybar process' grep -qF -- '-RTMIN+8 -x .waybar-wrapped' "$np_work/state/signal"
check 'now-playing: writes playing state status' 'Playing' "$(cat "$np_work/run/now-playing/status")"
check 'now-playing: writes state artist' 'Artist' "$(cat "$np_work/run/now-playing/artist")"
check 'now-playing: writes state album' 'Album' "$(cat "$np_work/run/now-playing/album")"
check 'now-playing: writes state title' 'Song' "$(cat "$np_work/run/now-playing/title")"
check 'now-playing: writes state art path' "$np_cover1" "$(cat "$np_work/run/now-playing/art")"
expect_pass 'now-playing: bar text has the time' grep -qF '"text":" Song - Artist - Album [0:30/3:00]"' "$np_work/run/now-playing/bar.json"
expect_pass 'now-playing: bar tooltip has the playback line' grep -qF 'Playing 0:30 / 3:00' "$np_work/run/now-playing/bar.json"
np_reset
np_follow Paused Artist 'Album Two' 'Track Two' track3 "file://$np_cover2" 180000000 >"$np_work/state/follow"
printf '45.6\n' >"$np_work/state/pos"
env "${np_env[@]}" bash modules/desktop/scripts/now-playing.sh >/dev/null 2>&1
check 'now-playing: decodes %20 in the state art path' "$np_cover2" "$(cat "$np_work/run/now-playing/art")"
check 'now-playing: paused sends no toast' '' "$(cat "$np_work/state/notify")"
expect_pass 'now-playing: paused bar has the paused class' grep -qF '"class":"paused"' "$np_work/run/now-playing/bar.json"
expect_pass 'now-playing: paused bar uses the Nerd Font pause icon' grep -qF '"text":" ' "$np_work/run/now-playing/bar.json"
expect_pass 'now-playing: paused bar shows the time' grep -qF '[0:45/3:00]' "$np_work/run/now-playing/bar.json"
np_reset
np_follow Playing Artist Album 'A very long song title that should be shortened before the clock' track4 "file://$np_cover1" 180000000 >"$np_work/state/follow"
printf '240.0\n' >"$np_work/state/pos"
env "${np_env[@]}" bash modules/desktop/scripts/now-playing.sh >/dev/null 2>&1
np_bar=$(cat "$np_work/run/now-playing/bar.json")
expect_pass 'now-playing: long title is truncated' grep -qF '…' <<<"$np_bar"
expect_pass 'now-playing: long title keeps the time visible' grep -qF '[3:00/3:00]' <<<"$np_bar"
expect_pass 'now-playing: position is clamped to the length' grep -qF '[3:00/3:00]' <<<"$np_bar"
expect_pass 'now-playing: long toast title is clipped' grep -qF '…' "$np_work/state/notify"
np_reset
np_long=$(printf '日%.0s' {1..45})
np_expect=$(printf '日%.0s' {1..39})
np_follow Playing '' '' "$np_long" track5 '' 0 >"$np_work/state/follow"
env "${np_env[@]}" LC_ALL=C bash modules/desktop/scripts/now-playing.sh >/dev/null 2>&1
np_bar=$(cat "$np_work/run/now-playing/bar.json")
expect_pass 'now-playing: truncates multibyte titles by characters in the C locale' grep -qF " ${np_expect}…" <<<"$np_bar"
np_reset
np_follow Stopped '' '' '' '' '' '' >"$np_work/state/follow"
env "${np_env[@]}" bash modules/desktop/scripts/now-playing.sh >/dev/null 2>&1
check 'now-playing: stop writes Stopped state' 'Stopped' "$(cat "$np_work/run/now-playing/status")"
check 'now-playing: stop clears the title' '' "$(cat "$np_work/run/now-playing/title")"
check 'now-playing: stop clears the artist' '' "$(cat "$np_work/run/now-playing/artist")"
check 'now-playing: stop clears the album' '' "$(cat "$np_work/run/now-playing/album")"
check 'now-playing: stop clears the bar text' '{"text":"","class":"","tooltip":""}' "$(cat "$np_work/run/now-playing/bar.json")"
expect_fail 'now-playing: stop removes the art file' test -e "$np_work/run/now-playing/art"
np_reset
: >"$np_work/state/follow"
np_rc=0
env "${np_env[@]}" bash modules/desktop/scripts/now-playing.sh >/dev/null 2>&1 || np_rc=$?
check 'now-playing: empty follow exits 0' '0' "$np_rc"
check 'now-playing: empty follow sends nothing' '' "$(cat "$np_work/state/notify")"
check 'now-playing: empty follow logs nothing extra' '1' "$(wc -l <"$np_work/state/log" | tr -d ' ')"

# volume.sh: wpctl changes the default sink and a small mako OSD replaces the
# previous toast with a progress bar through the value hint.
vol_work="$work/volume"
mkdir -p "$vol_work/bin" "$vol_work/run" "$vol_work/state"
cat >"$vol_work/bin/wpctl" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$VOL_STUB_LOG"
case ${1:-} in
get-volume)
	if [ -e "$VOL_STUB_MUTED" ]; then
		printf 'Volume: %s [MUTED]\n' "$(cat "$VOL_STUB_LEVEL")"
	else
		printf 'Volume: %s\n' "$(cat "$VOL_STUB_LEVEL")"
	fi
	;;
set-volume)
	arg=${3:-}
	awk -v v="$(cat "$VOL_STUB_LEVEL")" -v d="$arg" 'BEGIN {
		sign = (d ~ /%\+$/) ? 1 : -1;
		gsub(/[^0-9]/, "", d);
		v += sign * d / 100;
		if (v > 1) v = 1;
		if (v < 0) v = 0;
		printf "%.2f\n", v;
	}' >"$VOL_STUB_LEVEL"
	;;
set-mute)
	if [ -e "$VOL_STUB_MUTED" ]; then
		rm -f "$VOL_STUB_MUTED"
	else
		: >"$VOL_STUB_MUTED"
	fi
	;;
esac
STUB
cat >"$vol_work/bin/notify-send" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$VOL_STUB_NOTIFY"
n=$(($(cat "$VOL_STUB_COUNTER" 2>/dev/null || echo 0) + 1))
printf '%s\n' "$n" >"$VOL_STUB_COUNTER"
printf '%s\n' "$n"
STUB
chmod +x "$vol_work/bin/"*
vol_env=(
	XDG_RUNTIME_DIR="$vol_work/run"
	PATH="$vol_work/bin:$PATH"
	VOL_STUB_LOG="$vol_work/state/log"
	VOL_STUB_NOTIFY="$vol_work/state/notify"
	VOL_STUB_COUNTER="$vol_work/state/counter"
	VOL_STUB_LEVEL="$vol_work/state/level"
	VOL_STUB_MUTED="$vol_work/state/muted"
)
volume() {
	env "${vol_env[@]}" bash modules/desktop/scripts/volume.sh "$@"
}
vol_reset() {
	printf '0.40\n' >"$vol_work/state/level"
	rm -f "$vol_work/state/muted" "$vol_work/state/counter" "$vol_work/run/osd.notification-id"
	: >"$vol_work/state/log"
	: >"$vol_work/state/notify"
}
vol_reset
vol_rc=0
volume up >/dev/null 2>&1 || vol_rc=$?
check 'volume: up exits 0' '0' "$vol_rc"
check 'volume: up raises the sink by 5%' 'set-volume @DEFAULT_AUDIO_SINK@ 5%+' "$(sed -n 1p "$vol_work/state/log")"
check 'volume: up leaves the sink at 45%' '0.45' "$(cat "$vol_work/state/level")"
expect_pass 'volume: OSD uses the OSD app name' grep -qF -- '-a OSD' "$vol_work/state/notify"
expect_pass 'volume: up sets the progress bar' grep -qF -- '-h int:value:45' "$vol_work/state/notify"
expect_pass 'volume: up names the volume level' grep -qF 'Volume 45%' "$vol_work/state/notify"
check 'volume: first OSD is not a replacement' '0' "$(grep -c -- ' -r ' "$vol_work/state/notify" || true)"
volume down >/dev/null 2>&1
check 'volume: down lowers the sink to 40%' '0.40' "$(cat "$vol_work/state/level")"
expect_pass 'volume: second OSD replaces the first' grep -qF -- '-r 1' "$vol_work/state/notify"
volume mute >/dev/null 2>&1
expect_pass 'volume: mute toggles the sink' grep -qF 'set-mute @DEFAULT_AUDIO_SINK@ toggle' "$vol_work/state/log"
expect_pass 'volume: muted OSD says Muted' grep -qF 'Muted' "$vol_work/state/notify"
check 'volume: muted OSD shows an empty bar' '1' "$(tail -n 1 "$vol_work/state/notify" | grep -cF -- '-h int:value:0' || true)"
volume mute >/dev/null 2>&1
check 'volume: unmute keeps the level' '0.40' "$(cat "$vol_work/state/level")"
check 'volume: unmute OSD says the level' '1' "$(tail -n 1 "$vol_work/state/notify" | grep -cF 'Volume 40%' || true)"
vol_reset
volume mic-up >/dev/null 2>&1
check 'volume: mic-up raises the microphone' 'set-volume @DEFAULT_AUDIO_SOURCE@ 5%+' "$(sed -n 1p "$vol_work/state/log")"
check 'volume: mic-up leaves the microphone at 45%' '0.45' "$(cat "$vol_work/state/level")"
expect_pass 'volume: mic OSD names the microphone' grep -qF 'Mic 45%' "$vol_work/state/notify"
expect_pass 'volume: mic OSD sets the progress bar' grep -qF -- '-h int:value:45' "$vol_work/state/notify"
volume mic-down >/dev/null 2>&1
check 'volume: mic-down lowers the microphone to 40%' '0.40' "$(cat "$vol_work/state/level")"
volume mic-mute >/dev/null 2>&1
expect_pass 'volume: mic-mute toggles the microphone' grep -qF 'set-mute @DEFAULT_AUDIO_SOURCE@ toggle' "$vol_work/state/log"
expect_pass 'volume: muted microphone OSD says so' grep -qF 'Mic muted' "$vol_work/state/notify"
check 'volume: muted microphone OSD shows an empty bar' '1' "$(tail -n 1 "$vol_work/state/notify" | grep -cF -- '-h int:value:0' || true)"
volume mic-mute >/dev/null 2>&1
expect_pass 'volume: unmuted microphone OSD shows the level' grep -qF 'Mic 40%' "$vol_work/state/notify"
vol_reset
vol_rc=0
volume bogus >/dev/null 2>&1 || vol_rc=$?
check 'volume: invalid action exits 2' '2' "$vol_rc"
check 'volume: invalid action sends no OSD' '' "$(cat "$vol_work/state/notify")"

# bar-status.sh: one line of Waybar JSON for the VPN and DND modules from the
# wg-quick unit, the Proton profile marker and mako mode; CPU/RAM text plus
# click-only notification details.
bs_work="$work/bar-status"
mkdir -p "$bs_work/bin" "$bs_work/run"
cat >"$bs_work/bin/systemctl" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$BS_STUB_LOG"
[ "${1:-}" = is-active ] || exit 2
[ -e "$BS_STUB_UNIT" ]
STUB
cat >"$bs_work/bin/makoctl" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$BS_STUB_LOG"
if [ "${1:-}" = mode ]; then
	if [ -e "$BS_STUB_DND" ]; then echo do-not-disturb; else echo default; fi
fi
STUB
cat >"$bs_work/bin/notify-send" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$BS_NOTIFY_LOG"
STUB
cat >"$bs_work/bin/playerctl" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$BS_PLAYER_LOG"
[ ! -e "$BS_PLAYER_FAIL" ] || exit 1
case " $* " in
*" position "*) cat "$BS_PLAYER_POS" ;;
*) cat "$BS_PLAYER_META" ;;
esac
STUB
chmod +x "$bs_work/bin/"*
bs_env=(
	XDG_RUNTIME_DIR="$bs_work/run"
	PATH="$bs_work/bin:$PATH"
	PROTONVPN_ACTIVE="$bs_work/active"
	BS_STUB_UNIT="$bs_work/unit"
	BS_STUB_LOG="$bs_work/log"
	BS_STUB_DND="$bs_work/dnd"
	BS_NOTIFY_LOG="$bs_work/notify.log"
	BS_PLAYER_LOG="$bs_work/player.log"
	BS_PLAYER_META="$bs_work/player.meta"
	BS_PLAYER_POS="$bs_work/player.pos"
	BS_PLAYER_FAIL="$bs_work/player.fail"
)
bs_output() {
	env "${bs_env[@]}" bash modules/desktop/scripts/bar-status.sh "$@"
}
rm -f "$bs_work/unit" "$bs_work/active" "$bs_work/dnd" "$bs_work/log" \
	"$bs_work/run/now-playing/bar.json" "$bs_work/player.fail"
check 'bar-status: off VPN JSON' '{"text":"VPN off","class":"off","tooltip":"Proton VPN: off"}' "$(bs_output vpn)"
: >"$bs_work/unit"
printf 'nl\n' >"$bs_work/active"
check 'bar-status: active profile JSON' '{"text":"VPN nl","class":"active","tooltip":"Proton VPN: nl"}' "$(bs_output vpn)"
rm -f "$bs_work/active"
check 'bar-status: active without a profile says on' '{"text":"VPN on","class":"active","tooltip":"Proton VPN: on"}' "$(bs_output vpn)"
rm -f "$bs_work/dnd"
bs_dnd_off=$(bs_output dnd)
expect_pass 'bar-status: DND off has the on class' grep -qF '"class":"on"' <<<"$bs_dnd_off"
expect_pass 'bar-status: DND off tooltip' grep -qF '"tooltip":"Do not disturb: off"' <<<"$bs_dnd_off"
: >"$bs_work/dnd"
bs_dnd_on=$(bs_output dnd)
expect_pass 'bar-status: DND on has the dnd class' grep -qF '"class":"dnd"' <<<"$bs_dnd_on"
expect_pass 'bar-status: DND on tooltip' grep -qF '"tooltip":"Do not disturb: on"' <<<"$bs_dnd_on"
expect_pass 'bar-status: checks the wg-quick unit' grep -qF 'is-active --quiet wg-quick-proton' "$bs_work/log"
expect_pass 'bar-status: reads mako mode' grep -qF 'mode' "$bs_work/log"
: >"$bs_work/player.fail"
check 'bar-status: music with no state is empty JSON' '{"text":"","class":"","tooltip":""}' "$(bs_output music)"
mkdir -p "$bs_work/run/now-playing"
printf '{"text":" Song [0:30/3:00]","class":"paused","tooltip":"Song"}\n' >"$bs_work/run/now-playing/bar.json"
: >"$bs_work/player.log"
check 'bar-status: music prints bar.json' '{"text":" Song [0:30/3:00]","class":"paused","tooltip":"Song"}' "$(bs_output music)"
check 'bar-status: music uses bar.json without calling playerctl' '0' "$(wc -l <"$bs_work/player.log" | tr -d ' ')"
rm -f "$bs_work/player.fail"
printf 'Playing\x1fArtist\x1fAlbum\x1fSong\x1f180000000\n' >"$bs_work/player.meta"
printf '30.0\n' >"$bs_work/player.pos"
printf '{"text":"","class":"","tooltip":""}\n' >"$bs_work/run/now-playing/bar.json"
check 'bar-status: music falls back to playerctl when bar.json is empty' '{"text":" Song - Artist - Album [0:30/3:00]","class":"","tooltip":"Song\nArtist - Album\nPlaying 0:30 / 3:00"}' "$(bs_output music)"

# CPU/RAM modules: /proc/stat diff, MemAvailable, hwmon CPU temperature and
# click-only nvidia-smi details; the normal poll never queries the GPU.
mkdir -p "$bs_work/hwmon/hwmon0" "$bs_work/no-hwmon"
printf 'k10temp\n' >"$bs_work/hwmon/hwmon0/name"
printf '45500\n' >"$bs_work/hwmon/hwmon0/temp1_input"
printf 'cpu  100 0 100 800 0 0 0 0\n' >"$bs_work/stat"
printf 'MemTotal:       16777216 kB\nMemAvailable:    4194304 kB\nMemFree:         1024000 kB\nBuffers:          512000 kB\nCached:          2048000 kB\n' >"$bs_work/meminfo"
cat >"$bs_work/bin/nvidia-smi" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$NVIDIA_STUB_LOG"
[ ! -e "$NVIDIA_STUB_FAIL" ] || exit 1
if [ -e "$NVIDIA_STUB_PARTIAL" ]; then
	printf '52.57, [N/A], 4096.0, 8192.0\n'
	exit 0
fi
printf '52.57, 17.4, 4096.0, 8192.0\n'
STUB
chmod +x "$bs_work/bin/nvidia-smi"
bs_cpu_env=(
	"${bs_env[@]}"
	BAR_CPU_STAT="$bs_work/stat"
	BAR_MEMINFO="$bs_work/meminfo"
	BAR_HWMON_DIR="$bs_work/hwmon"
	NVIDIA_SMI="$bs_work/bin/nvidia-smi"
	NVIDIA_STUB_LOG="$bs_work/nvidia.log"
	NVIDIA_STUB_FAIL="$bs_work/nvidia.fail"
	NVIDIA_STUB_PARTIAL="$bs_work/nvidia.partial"
)
bs_cpu_output() {
	env "${bs_cpu_env[@]}" bash modules/desktop/scripts/bar-status.sh "$@"
}
rm -f "$bs_work/run/bar-cpu.state" "$bs_work/run/bar-gpu.cache" "$bs_work/nvidia.log" \
	"$bs_work/nvidia.fail" "$bs_work/nvidia.partial" "$bs_work/notify.log"
: >"$bs_work/nvidia.log"
: >"$bs_work/notify.log"
bs_cpu=$(bs_cpu_output cpu)
check 'bar-status: CPU first sample uses the boot average' '{"text":"CPU 20%","class":""}' "$bs_cpu"
check 'bar-status: CPU polling does not query the GPU' '0' "$(wc -l <"$bs_work/nvidia.log" | tr -d ' ')"
printf 'cpu  200 0 200 1200 0 0 0 0\n' >"$bs_work/stat"
bs_cpu=$(bs_cpu_output cpu)
check 'bar-status: CPU second sample uses the delta' '{"text":"CPU 33%","class":""}' "$bs_cpu"
bs_ram=$(bs_cpu_output ram)
check 'bar-status: RAM text shows used percentage' '{"text":"RAM 75%","class":""}' "$bs_ram"
check 'bar-status: RAM polling does not query the GPU' '0' "$(wc -l <"$bs_work/nvidia.log" | tr -d ' ')"
printf 'cpu  300 0 300 1800 0 0 0 0\n' >"$bs_work/stat"
: >"$bs_work/notify.log"
: >"$bs_work/nvidia.log"
bs_cpu_output cpu-click >/dev/null
check 'bar-status: CPU click queries the GPU freshly' '1' "$(wc -l <"$bs_work/nvidia.log" | tr -d ' ')"
expect_pass 'bar-status: CPU click notifies usage and temperature' grep -qF -- '-a System CPU 25% · 46°C GPU 17% · 53°C' "$bs_work/notify.log"
expect_fail 'bar-status: GPU query leaves no cache file' test -e "$bs_work/run/bar-gpu.cache"
: >"$bs_work/notify.log"
: >"$bs_work/nvidia.log"
bs_cpu_output ram-click >/dev/null
check 'bar-status: RAM click queries the GPU freshly' '1' "$(wc -l <"$bs_work/nvidia.log" | tr -d ' ')"
expect_pass 'bar-status: RAM click notifies RAM and VRAM' grep -qF -- '-a System RAM 12.0 / 16.0 GiB (75%) VRAM 4.0 / 8.0 GiB (50%)' "$bs_work/notify.log"
: >"$bs_work/nvidia.partial"
: >"$bs_work/notify.log"
printf 'cpu  500 0 500 3000 0 0 0 0\n' >"$bs_work/stat"
bs_cpu_output cpu-click >/dev/null
expect_pass 'bar-status: missing GPU utilization keeps the temperature' grep -qF 'GPU n/a · 53°C' "$bs_work/notify.log"
: >"$bs_work/notify.log"
bs_cpu_output ram-click >/dev/null
expect_pass 'bar-status: missing GPU utilization still reports VRAM' grep -qF 'VRAM 4.0 / 8.0 GiB (50%)' "$bs_work/notify.log"
rm -f "$bs_work/nvidia.partial"
: >"$bs_work/nvidia.fail"
: >"$bs_work/notify.log"
printf 'cpu  400 0 400 2400 0 0 0 0\n' >"$bs_work/stat"
bs_cpu_output cpu-click >/dev/null
expect_pass 'bar-status: missing GPU data shows n/a in the CPU click' grep -qF 'GPU n/a' "$bs_work/notify.log"
: >"$bs_work/notify.log"
bs_cpu_output ram-click >/dev/null
expect_pass 'bar-status: missing GPU data shows VRAM n/a in the RAM click' grep -qF 'VRAM n/a' "$bs_work/notify.log"
rm -f "$bs_work/run/bar-cpu.state"
: >"$bs_work/notify.log"
env "${bs_cpu_env[@]}" BAR_HWMON_DIR="$bs_work/no-hwmon" bash modules/desktop/scripts/bar-status.sh cpu-click >/dev/null
expect_pass 'bar-status: CPU click without hwmon shows n/a temperature' grep -qF 'CPU 25% · n/a' "$bs_work/notify.log"
expect_fail 'bar-status: no GPU cache file is written' test -e "$bs_work/run/bar-gpu.cache"
bs_rc=0
bs_output bogus >/dev/null 2>&1 || bs_rc=$?
check 'bar-status: invalid usage exits 2' '2' "$bs_rc"

# side-peek.sh: show sends a Peek notification with the cover/title/artist and
# remembers its id; hide dismisses only that id and forgets it.
sp_work="$work/side-peek"
mkdir -p "$sp_work/bin" "$sp_work/run/now-playing" "$sp_work/state"
cat >"$sp_work/bin/notify-send" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$SP_STUB_NOTIFY"
n=$(($(cat "$SP_STUB_COUNTER" 2>/dev/null || echo 0) + 1))
printf '%s\n' "$n" >"$SP_STUB_COUNTER"
printf '%s\n' "$n"
STUB
cat >"$sp_work/bin/makoctl" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$SP_STUB_LOG"
STUB
chmod +x "$sp_work/bin/"*
sp_env=(
	XDG_RUNTIME_DIR="$sp_work/run"
	PATH="$sp_work/bin:$PATH"
	SP_STUB_NOTIFY="$sp_work/state/notify"
	SP_STUB_LOG="$sp_work/state/log"
	SP_STUB_COUNTER="$sp_work/state/counter"
)
sp_cover="$sp_work/cover.png"
: >"$sp_cover"
sp_state() {
	printf '%s\n' "$1" >"$sp_work/run/now-playing/status"
	printf '%s\n' "$2" >"$sp_work/run/now-playing/artist"
	printf '%s\n' "$3" >"$sp_work/run/now-playing/title"
	if [ -n "${4:-}" ]; then printf '%s\n' "$4" >"$sp_work/run/now-playing/art"; else rm -f "$sp_work/run/now-playing/art"; fi
}
sp_run() {
	env "${sp_env[@]}" bash modules/desktop/scripts/side-peek.sh "$@"
}
sp_reset() {
	: >"$sp_work/state/notify"
	: >"$sp_work/state/log"
	rm -f "$sp_work/state/counter" "$sp_work/run/side-peek.id"
}
sp_reset
sp_state Playing Artist Song "$sp_cover"
sp_rc=0
sp_run show >/dev/null 2>&1 || sp_rc=$?
check 'side-peek: show exits 0' '0' "$sp_rc"
expect_pass 'side-peek: show sends the cover, title and artist' grep -qF -- "-a Peek -p -i $sp_cover Song Artist" "$sp_work/state/notify"
check 'side-peek: show remembers the notification id' '1' "$(cat "$sp_work/run/side-peek.id")"
sp_run hide >/dev/null 2>&1
check 'side-peek: hide dismisses only that id from history' 'dismiss -h -n 1' "$(cat "$sp_work/state/log")"
expect_fail 'side-peek: hide removes the id file' test -e "$sp_work/run/side-peek.id"
sp_reset
sp_state Playing Artist Song "$sp_cover"
sp_run show >/dev/null 2>&1
sp_run show >/dev/null 2>&1
check 'side-peek: a second show dismisses the first card' 'dismiss -h -n 1' "$(cat "$sp_work/state/log")"
check 'side-peek: a second show keeps the new id' '2' "$(cat "$sp_work/run/side-peek.id")"
sp_reset
sp_state Stopped '' '' ''
sp_run show >/dev/null 2>&1
expect_pass 'side-peek: stopped shows Nothing playing' grep -qF 'Nothing playing' "$sp_work/state/notify"
expect_pass 'side-peek: missing cover falls back to music-note.png' grep -qF 'music-note.png' "$sp_work/state/notify"
sp_reset
sp_run hide >/dev/null 2>&1
check 'side-peek: hide with no card is quiet' '' "$(cat "$sp_work/state/log")"
sp_rc=0
sp_run bogus >/dev/null 2>&1 || sp_rc=$?
check 'side-peek: invalid action exits 2' '2' "$sp_rc"

# media-osd.sh: remaining time and elapsed bar for the active player, actions
# run playerctl first, and stopping shows no OSD.
mo_work="$work/media-osd"
mkdir -p "$mo_work/bin" "$mo_work/run" "$mo_work/state"
cat >"$mo_work/bin/playerctl" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$MO_STUB_LOG"
if [ "${1:-}" = --player=playerctld ]; then
	if [ "${2:-}" = position ]; then
		cat "$MO_STUB_POS"
	else
		cat "$MO_STUB_META"
	fi
fi
STUB
cat >"$mo_work/bin/notify-send" <<'STUB'
#!/usr/bin/env bash
printf '%s\n' "$*" >>"$MO_STUB_NOTIFY"
n=$(($(cat "$MO_STUB_COUNTER" 2>/dev/null || echo 0) + 1))
printf '%s\n' "$n" >"$MO_STUB_COUNTER"
printf '%s\n' "$n"
STUB
chmod +x "$mo_work/bin/"*
mo_env=(
	XDG_RUNTIME_DIR="$mo_work/run"
	PATH="$mo_work/bin:$PATH"
	MO_STUB_LOG="$mo_work/state/log"
	MO_STUB_NOTIFY="$mo_work/state/notify"
	MO_STUB_COUNTER="$mo_work/state/counter"
	MO_STUB_META="$mo_work/state/meta"
	MO_STUB_POS="$mo_work/state/pos"
)
mo_meta() {
	printf '%s\x1f%s\x1f%s' "$1" "$2" "$3" >"$mo_work/state/meta"
}
mo_reset() {
	: >"$mo_work/state/log"
	: >"$mo_work/state/notify"
	rm -f "$mo_work/state/counter" "$mo_work/run/osd.notification-id"
}
mo_run() {
	env "${mo_env[@]}" bash modules/desktop/scripts/media-osd.sh "$@"
}
mo_reset
mo_meta Playing 120000000 Song
printf '30.0\n' >"$mo_work/state/pos"
mo_rc=0
mo_run >/dev/null 2>&1 || mo_rc=$?
check 'media-osd: no action exits 0' '0' "$mo_rc"
expect_pass 'media-osd: reads playerctld metadata and position' grep -qF -- '--player=playerctld metadata --format' "$mo_work/state/log"
expect_pass 'media-osd: summary is the remaining time' grep -qF '1:30 left' "$mo_work/state/notify"
expect_pass 'media-osd: body is the title' grep -qF 'Song' "$mo_work/state/notify"
expect_pass 'media-osd: OSD uses the OSD app name and timeout' grep -qF -- '-a OSD -p -t 1200' "$mo_work/state/notify"
expect_pass 'media-osd: elapsed bar is 25 percent' grep -qF -- '-h int:value:25' "$mo_work/state/notify"
check 'media-osd: first OSD is not a replacement' '0' "$(grep -c -- ' -r ' "$mo_work/state/notify" || true)"
: >"$mo_work/state/log"
: >"$mo_work/state/notify"
mo_run play-pause >/dev/null 2>&1
check 'media-osd: action runs playerctl first' play-pause "$(sed -n 1p "$mo_work/state/log")"
expect_pass 'media-osd: next OSD replaces the previous one' grep -qF -- '-r 1' "$mo_work/state/notify"
mo_reset
mo_meta Stopped 120000000 Song
mo_run >/dev/null 2>&1
expect_pass 'media-osd: stopped player says nothing is playing' grep -qF 'Nothing playing' "$mo_work/state/notify"
expect_fail 'media-osd: nothing-playing OSD has no bar value' grep -qF -- '-h int:value' "$mo_work/state/notify"
mo_reset
mo_meta Playing 3725000000 Long
printf '0\n' >"$mo_work/state/pos"
mo_run >/dev/null 2>&1
expect_pass 'media-osd: hours use H:MM:SS' grep -qF '1:02:05 left' "$mo_work/state/notify"
expect_pass 'media-osd: start of track is an empty bar' grep -qF -- '-h int:value:0' "$mo_work/state/notify"
mo_reset
mo_meta Playing 120000000 Song
printf '30.0\n' >"$mo_work/state/pos"
mo_run stop >/dev/null 2>&1
check 'media-osd: stop runs playerctl stop' stop "$(sed -n 1p "$mo_work/state/log")"
check 'media-osd: stop shows no OSD' '' "$(cat "$mo_work/state/notify")"
mo_reset
mo_rc=0
mo_run bogus >/dev/null 2>&1 || mo_rc=$?
check 'media-osd: invalid action exits 2' '2' "$mo_rc"
check 'media-osd: invalid action sends no OSD' '' "$(cat "$mo_work/state/notify")"

# A criteria value with a space must be quoted in the mako config; an unquoted
# [app-name=Now playing] fails to parse and leaves the default top-right toasts.
expect_pass 'mako: Now playing criteria is quoted' grep -qF 'app-name=\"Now playing\"' modules/desktop/shell.nix
expect_pass 'mako: Now playing sits at the top centre' grep -qF 'anchor = "top-center"' modules/desktop/shell.nix
expect_pass 'mako: Now playing keeps the top margin' grep -qF 'margin = 48;' modules/desktop/shell.nix
expect_pass 'mako: Peek criteria exists' grep -qF 'app-name=Peek' modules/desktop/shell.nix
expect_pass 'mako: Now playing uses the smaller card' grep -qF 'width = 300' modules/desktop/shell.nix
expect_pass 'mako: Now playing card has a smaller height' grep -qF 'height = 104' modules/desktop/shell.nix
expect_pass 'mako: Now playing shows the smaller cover' grep -qF 'max-icon-size = 48' modules/desktop/shell.nix
# shellcheck disable=SC2016 # literal Nix interpolation in the source text
expect_pass 'mako: Now playing uses 11 pt sans' grep -qF 'font = "${sans} 11"' modules/desktop/shell.nix
expect_fail 'mako: Now playing title span is gone' grep -qF '13312' modules/desktop/shell.nix
expect_fail 'mako: Now playing countdown is not small' grep -qF '<small>%r</small>' modules/desktop/shell.nix
expect_pass 'mako: Now playing timeout is 3 s' grep -qF 'default-timeout = 3000' modules/desktop/shell.nix
np_block=$(sed -n '/"app-name=\\"Now playing\\"" = {/,/^          };/p' modules/desktop/shell.nix)
expect_pass 'mako: Now playing text is centred' grep -qF 'text-alignment = "center"' <<<"$np_block"
expect_fail 'mako: Now playing has no countdown specifier' grep -qF '%r' <<<"$np_block"
expect_pass 'mako: Peek width matches the 224 px art' grep -qF 'width = 248' modules/desktop/shell.nix
expect_pass 'mako: Peek height has text room' grep -qF 'height = 360' modules/desktop/shell.nix
expect_pass 'mako: Peek art is 224 px' grep -qF 'max-icon-size = 224' modules/desktop/shell.nix
# shellcheck disable=SC2016 # literal Nix interpolation in the source text
expect_pass 'mako: Peek uses 12 pt sans' grep -qF 'font = "${sans} 12"' modules/desktop/shell.nix
expect_fail 'mako: Peek body is not small' grep -qF '<small>%b</small>' modules/desktop/shell.nix
expect_pass 'mako: normal toasts sit below the bar on the right' grep -qF 'margin = "48,8,8,8"' modules/desktop/shell.nix
# shellcheck disable=SC2016 # literal Nix interpolation in the source text
expect_pass 'mako: normal toasts use the larger sans font' grep -qF 'mkForce "${sans} 14"' modules/desktop/shell.nix
expect_pass 'mako: normal toasts use the smaller icon' grep -qF 'max-icon-size = 40' modules/desktop/shell.nix
expect_pass 'mako: normal toasts pause on hover' grep -qF 'pause-on-hover = true' modules/desktop/shell.nix
expect_pass 'mako: OSD does not pause on hover' grep -qF 'pause-on-hover = false' modules/desktop/shell.nix
# shellcheck disable=SC2016 # literal Nix interpolation in the source text
expect_pass 'mako: normal notifications use the OSD progress colour' grep -qF 'progress-color = pkgs.lib.mkForce "over ${color "base07"}"' modules/desktop/shell.nix
check 'mako: normal toasts align right' '1' "$(grep -c 'text-alignment = "right"' modules/desktop/shell.nix)"
peek_block=$(sed -n '/"app-name=Peek" = {/,/^          };/p' modules/desktop/shell.nix)
expect_pass 'mako: Peek text is centred' grep -qF 'text-alignment = "center"' <<<"$peek_block"
# shellcheck disable=SC2016 # literal Nix interpolation in the source text
expect_pass 'mako: OSD progress is dark' grep -qF 'progress-color = "over ${color "base07"}"' modules/desktop/shell.nix
expect_pass 'mako: toasts show the countdown specifier' grep -qF '%r' modules/desktop/shell.nix
expect_pass 'mako: local timeout patch adds %r' grep -qF "case 'r':" modules/desktop/mako-timeout.patch
expect_pass 'mako: patch adds pause-on-hover' grep -qF 'pause-on-hover' modules/desktop/mako-timeout.patch
expect_pass 'mako: patch shows remaining seconds' grep -qF 's left</small>' modules/desktop/mako-timeout.patch
expect_fail 'mako: patch has no hash bar' grep -qF "line[pos++] = '#'" modules/desktop/mako-timeout.patch
expect_fail 'mako: patch does not measure hash text' grep -qF 'countdown_text_width' modules/desktop/mako-timeout.patch
expect_pass 'mako: patch draws a timeout progress fill' grep -qF 'progress = (int)(remaining_ms * 100 / notif->timeout_total);' modules/desktop/mako-timeout.patch
expect_pass 'mako: timeout fill drains from the left' grep -qF 'progress_x += progress_area_width - progress_width;' modules/desktop/mako-timeout.patch
expect_pass 'mako: timeout fill needs the %r format' grep -qF 'strstr(style->format, "%r")' modules/desktop/mako-timeout.patch
expect_pass 'mako: patch redraws the countdown every second' grep -qF 'event_loop, 1000,' modules/desktop/mako-timeout.patch
expect_fail 'mako: patch does not redraw every 100 ms' grep -qF 'event_loop, 100,' modules/desktop/mako-timeout.patch
expect_fail 'mako: patch no longer uses the fixed five-hash bar' grep -qF 'remaining_ms * 5' modules/desktop/mako-timeout.patch
expect_pass 'mako: patch tracks hover around hotspots' grep -qF 'update_pointer_hover' modules/desktop/mako-timeout.patch
expect_pass 'mako: patch centres top-icon text once' grep -qF 'if (style->text_alignment == PANGO_ALIGN_LEFT) {' modules/desktop/mako-timeout.patch
expect_pass 'mako: mako restarts when the config changes' grep -qF 'config.xdg.configFile."mako/config".source' modules/desktop/shell.nix
expect_fail 'waybar: workspaces have no window-rewrite' grep -qF 'window-rewrite' modules/desktop/shell.nix
expect_pass 'waybar: workspaces use the plain id format' grep -qF 'format = "{id}"' modules/desktop/shell.nix
# shellcheck disable=SC2016 # literal Nix interpolation in the source text
expect_pass 'waybar: workspace highlight uses a background' grep -qF 'background: ${color "base02"}' modules/desktop/shell.nix
expect_pass 'waybar: workspace hover uses workspace-hover' grep -qF 'button.workspace-hover' modules/desktop/shell.nix
expect_pass 'waybar: now-playing uses the custom JSON module' grep -qF 'bar-status.sh music' modules/desktop/shell.nix
expect_pass 'waybar: now-playing escapes Pango markup' grep -qF 'escape = true' modules/desktop/shell.nix
expect_pass 'waybar: CPU uses the custom module' grep -qF 'bar-status.sh cpu' modules/desktop/shell.nix
expect_pass 'waybar: RAM uses the custom module' grep -qF 'bar-status.sh ram' modules/desktop/shell.nix
# shellcheck disable=SC2016 # literal Nix interpolation in the source text
expect_pass 'waybar: CPU stats open on click' grep -qF 'on-click = "${scripts}/bar-status.sh cpu-click"' modules/desktop/shell.nix
# shellcheck disable=SC2016 # literal Nix interpolation in the source text
expect_pass 'waybar: RAM stats open on click' grep -qF 'on-click = "${scripts}/bar-status.sh ram-click"' modules/desktop/shell.nix
check 'waybar: CPU and RAM poll every 10 s' '2' "$(grep -c 'interval = 10;' modules/desktop/shell.nix | tr -d ' ')"
check 'waybar: VPN polls every 30 s' '1' "$(grep -c 'interval = 30;' modules/desktop/shell.nix | tr -d ' ')"
expect_fail 'waybar: no 5 s polling remains' grep -qF 'interval = 5;' modules/desktop/shell.nix
expect_fail 'waybar: no 2 s DND polling remains' grep -qF 'interval = 2;' modules/desktop/shell.nix
expect_pass 'waybar: DND refreshes on signal 9' grep -qF 'signal = 9' modules/desktop/shell.nix
check 'waybar: hover tooltips are disabled on five modules' '5' "$(grep -c 'tooltip = false' modules/desktop/shell.nix | tr -d ' ')"
expect_pass 'waybar: stats modules disable hover tooltips' grep -qF 'tooltip = false' modules/desktop/shell.nix
expect_pass 'waybar: restarts when config or style changes' grep -qF 'X-Restart-Triggers' modules/desktop/shell.nix
expect_pass 'session: now-playing restarts when the script changes' grep -qF 'X-Restart-Triggers' modules/desktop/session.nix
expect_pass 'hyprland: SUPER+N signals Waybar 9' grep -qF 'pkill -RTMIN+9 -x .waybar-wrapped' modules/desktop/hyprland.lua
expect_pass 'now-playing: signals the wrapped Waybar process' grep -qF 'pkill -RTMIN+8 -x .waybar-wrapped' modules/desktop/scripts/now-playing.sh
expect_pass 'waybar: do-not-disturb bell is larger' grep -qF '#custom-dnd { font-size: 16pt; }' modules/desktop/shell.nix
expect_pass 'yapfast: Hyprland skips winit gain_focus' grep -qF 'gain_focus would leave the window marked urgent' modules/apps/yapfast-hyprland-focus.patch
expect_pass 'yapfast: Hyprland focus retries for a new window' grep -qF 'for attempt in 0..10' modules/apps/yapfast-hyprland-focus.patch
expect_pass 'nightcap: Mac desktop entry is labelled' grep -qF 'Name=Nightcap (Mac)' modules/gaming/games.nix
expect_pass 'nightcap: Android desktop entry is labelled' grep -qF 'Name=Nightcap (Android)' modules/gaming/games.nix
expect_pass 'now-playing: playing prefix uses the Nerd Font play icon' grep -qF "prefix=' '" modules/desktop/scripts/now-playing.sh
expect_pass 'now-playing: paused prefix uses the Nerd Font pause icon' grep -qF "prefix=' '" modules/desktop/scripts/now-playing.sh
expect_pass 'bar-status: fallback playing prefix uses the Nerd Font play icon' grep -qF "prefix=' '" modules/desktop/scripts/bar-status.sh
expect_pass 'bar-status: fallback paused prefix uses the Nerd Font pause icon' grep -qF "prefix=' '" modules/desktop/scripts/bar-status.sh
expect_pass 'bar-status: tries the booted system nvidia-smi' grep -qF '/run/booted-system/sw/bin/nvidia-smi' modules/desktop/scripts/bar-status.sh
expect_pass 'bar-status: accepts decimal nvidia-smi values' grep -qF '([.][0-9]+)?' modules/desktop/scripts/bar-status.sh
# The host smoke test must name the units that replaced Quickshell and the old agent.
expect_pass 'post-switch: checks top bar, side peek, wallpaper and polkit-gnome' grep -qF 'waybar side-peek mako wallpaper polkit-gnome' scripts/post-switch.sh

echo "== $passed passed, $failed failed =="
[ "$failed" -eq 0 ]
