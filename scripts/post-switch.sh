#!/usr/bin/env bash
# Read-only smoke test for the state a `nixos-rebuild switch` is supposed to
# produce. Nothing here changes the system: it only asks the running session and
# the store whether the configuration arrived.
#
# scripts/check.sh proves the config evaluates and builds; scripts/check-session.sh
# proves Hyprland accepts it. Neither can tell you that /etc/shells was updated,
# that the Noctalia or media units actually started, that a credential file kept
# its 0600 mode, or that no unit failed on boot -- and those are exactly the
# things that were checked by hand after every switch.
#
#   ./scripts/post-switch.sh
#
# Host only: it reads the host's systemd, journal and real home directory.
# Exit status: 0 every check passed (warnings are advisory), 1 a check failed,
# 2 it could not run here (no system bus, e.g. inside the agent sandbox).
# Checks that cannot run (no Hyprland session, no systemd user manager) are
# reported as skipped instead of failing.
set -euo pipefail

failed=0
warned=0

pass() { printf 'ok    %s\n' "$1"; }
fail() {
	printf 'FAIL  %s\n' "$1"
	failed=1
}
warn() {
	printf 'warn  %s\n' "$1"
	warned=1
}
skip() { printf 'skip  %s (%s)\n' "$1" "$2"; }
note() { printf 'note  %s\n' "$1"; }

# Inside freebuff-box /run is a tmpfs, so there is no system bus and $HOME is
# the sandbox home; the unit and credential checks would be meaningless. Exit 2
# for "cannot run here" rather than letting the empty skips read as a pass.
if [ ! -S /run/dbus/system_bus_socket ]; then
	echo "post-switch: no system bus at /run/dbus/system_bus_socket" >&2
	echo "post-switch: run this on the host, not inside the agent sandbox" >&2
	exit 2
fi

# `systemctl --user` needs a user manager bus; it is absent when this runs from a
# plain SSH login rather than the desktop session. Every user-unit check below
# reports that as a skip instead of failing.
user_manager=0
if systemctl --user show-environment >/dev/null 2>&1; then
	user_manager=1
fi

# Noctalia keeps a single-instance lock, so a copy started by Hyprland's old
# `exec` (before it became a unit) makes the unit exit 1 with "already running".
# That is a stale session, not a broken unit, and only a relogin fixes it. The
# process is the home-manager wrapper, so comm reads ".noctalia-wrapped"
# (truncated to 15 bytes), not "noctalia".
noctalia_running() {
	local comm
	for comm in /proc/[0-9]*/comm; do
		case $(cat "$comm" 2>/dev/null) in
		*noctalia*) return 0 ;;
		esac
	done
	return 1
}

echo "== login shell =="
login_user=$(id -un)
user_shell=$(getent passwd "$login_user" | cut -d: -f7)
if [ -z "$user_shell" ]; then
	fail "user $login_user has no passwd entry"
elif grep -qxF "$user_shell" /etc/shells; then
	pass "$login_user's login shell $user_shell is listed in /etc/shells"
else
	fail "$login_user's login shell '$user_shell' is not in /etc/shells (chsh and polkit would refuse it)"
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

echo "== user units =="
# A failed user unit is the other half of `systemctl --failed`, which only looks
# at system units; a broken scrobbler or noctalia would otherwise stay silent
# until someone opened a status page by hand.
if [ "$user_manager" -eq 0 ]; then
	skip "systemctl --user --failed" "no systemd user manager for this user"
elif ! failed_user_units=$(systemctl --user --failed --no-legend --plain 2>/dev/null); then
	fail "systemctl --user --failed did not run"
elif [ -z "$failed_user_units" ]; then
	pass "no failed user units"
else
	fail "failed user units:"
	printf '%s\n' "$failed_user_units"
fi

echo "== media units =="
if [ "$user_manager" -eq 0 ]; then
	skip "media units" "no systemd user manager for this user"
else
	# The two scrobblers are deliberately inactive until their credential file
	# exists (modules/music/default.nix makes systemd skip them), so a missing or
	# empty file is a skip, not a failure. mpd, mpd-mpris, playerctld and the
	# analysis timer have no such precondition and are expected to be up.
	for unit in mpd mpd-mpris playerctld listenbrainz-mpd mpdscribble blissify-analyze.timer; do
		case $unit in
		listenbrainz-mpd) cred="${XDG_CONFIG_HOME:-$HOME/.config}/listenbrainz-mpd/token" ;;
		mpdscribble) cred="${XDG_CONFIG_HOME:-$HOME/.config}/mpdscribble/lastfm-password" ;;
		*) cred="" ;;
		esac
		if [ -n "$cred" ] && [ ! -s "$cred" ]; then
			skip "$unit" "credential file is missing or empty"
			continue
		fi
		if state=$(systemctl --user is-active "$unit" 2>/dev/null) && [ "$state" = active ]; then
			pass "$unit is active"
		else
			fail "$unit is ${state:-unknown} (systemctl --user status $unit)"
		fi
	done
fi

echo "== credential modes =="
# The token and password files are read by systemd units and the AcoustID key by
# beets; all three are created by hand, so nothing but this check notices a mode
# that a umask or an editor changed to 0644.
for cred in \
	"${XDG_CONFIG_HOME:-$HOME/.config}/listenbrainz-mpd/token" \
	"${XDG_CONFIG_HOME:-$HOME/.config}/mpdscribble/lastfm-password" \
	"${XDG_CONFIG_HOME:-$HOME/.config}/beets/acoustid-key"; do
	if [ ! -e "$cred" ]; then
		skip "${cred#"$HOME"/}" "not created yet"
	elif ! mode=$(stat -c %a -- "$cred" 2>/dev/null); then
		fail "could not read the mode of $cred"
	elif [ "$mode" = 600 ]; then
		pass "${cred#"$HOME"/} is mode 0600"
	else
		fail "${cred#"$HOME"/} is mode $mode, expected 0600 (chmod 600 it)"
	fi
done

echo "== noctalia =="
if [ "$user_manager" -eq 0 ]; then
	skip "noctalia.service" "no systemd user manager for this user"
elif state=$(systemctl --user is-active noctalia 2>/dev/null) && [ "$state" = active ]; then
	pass "noctalia.service is active"
elif noctalia_running; then
	skip "noctalia.service" "a noctalia from before the switch holds the instance lock; relogin to hand it to the unit"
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
	# A failing hyprctl (the compositor went away since the signature was read)
	# is reported as its own failure: under `set -e` the assignment would end the
	# script with no message, skipping the generation diff and the summary below.
	if ! config_errors=$(hyprctl configerrors 2>&1 | sed -e 's/[[:space:]]*$//'); then
		fail "hyprctl configerrors did not run (is the compositor still up?)"
	elif [ -z "$config_errors" ] || [ "$config_errors" = "no errors" ]; then
		pass "hyprctl reports no config errors"
	else
		fail "hyprctl configerrors:"
		printf '%s\n' "$config_errors"
	fi
fi

echo "== nvidia driver =="
# A switch that bumps the NVIDIA driver updates the userspace libraries at
# once, but the old kernel module stays loaded until the next reboot; new GPU
# clients then fail with "NVRM: API mismatch". Compare the loaded module with
# the module file of the current system generation. Advisory: the switch is
# fine, the fix is a reboot.
if [ ! -r /sys/module/nvidia/version ]; then
	skip "nvidia driver" "nvidia kernel module is not loaded"
elif ! command -v modinfo >/dev/null 2>&1; then
	skip "nvidia driver" "modinfo is not on PATH"
else
	loaded=$(cat /sys/module/nvidia/version)
	modules_dir="/run/current-system/kernel-modules/lib/modules/$(uname -r)"
	module=$(find "$modules_dir" \
		\( -name 'nvidia.ko' -o -name 'nvidia.ko.zst' -o -name 'nvidia.ko.xz' -o -name 'nvidia.ko.gz' \) \
		-print -quit 2>/dev/null || true)
	if [ -z "$module" ]; then
		warn "no NVIDIA module for kernel $(uname -r) in the current system; reboot to load the new kernel and driver"
	elif ! built=$(modinfo -F version "$module" 2>/dev/null) || [ -z "$built" ]; then
		skip "nvidia driver" "could not read the module version from $module"
	elif [ "$built" = "$loaded" ]; then
		pass "nvidia kernel module $loaded matches the current system"
	else
		warn "loaded NVIDIA kernel module $loaded differs from $built in the current system; reboot before starting GPU apps"
	fi
fi

echo "== journal errors =="
# Advisory: boot-time errors include expected ones (for example a unit that
# starts before its device), so this reports a bounded digest instead of failing
# the switch. `-q` removes the "-- Logs begin" header, which would otherwise
# count as a line. A journal this user cannot read is a skip, not a failure.
if ! journal_errors=$(journalctl -b -p err --no-pager -q -n 20 2>/dev/null); then
	skip "journalctl -b -p err" "the journal is not readable for this user"
elif [ -z "$journal_errors" ]; then
	pass "no error-level journal entries this boot"
else
	note "$(printf '%s\n' "$journal_errors" | grep -c .) error-level journal line(s) (last 20):"
	printf '%s\n' "$journal_errors"
fi

echo "== generation diff =="
# The previous system generation, so a package that silently disappeared reads as
# a removal here instead of surfacing weeks later as a missing command. This is
# `nix store diff-closures`, which is built in -- nvd only prettifies it, and
# asking nvd here would drag a devShell into a read-only smoke test.
mapfile -t generations < <(
	find /nix/var/nix/profiles -maxdepth 1 -name 'system-*-link' -printf '%f\n' 2>/dev/null |
		sed -n 's/^system-\([0-9]\+\)-link$/\1/p' | sort -n
)
if [ "${#generations[@]}" -lt 2 ]; then
	skip "generation diff" "only one system generation exists"
else
	prev_generation=${generations[-2]}
	newest_generation=${generations[-1]}
	# `nix store diff-closures` exits 0 whether or not the closures differ, so a
	# non-zero status means it did not run at all and is reported rather than
	# swallowed.
	#
	# The second argument is resolved first: /run/current-system is a symlink into
	# the store on a normal host, but a bind-mounted directory inside the agent
	# sandbox, where diff-closures would look for a flake.nix inside it. The newest
	# profile generation is the same system whenever activation ran.
	after=/run/current-system
	resolved=$(readlink -f /run/current-system 2>/dev/null) || resolved=/run/current-system
	case "$resolved" in
	/nix/store/*) after=$resolved ;;
	*) after="/nix/var/nix/profiles/system-$newest_generation-link" ;;
	esac
	if ! nix store diff-closures "/nix/var/nix/profiles/system-$prev_generation-link" "$after"; then
		fail "nix store diff-closures did not run"
	fi
fi

if [ "$failed" -ne 0 ]; then
	echo "== some checks failed ==" >&2
	exit 1
fi

if [ "$warned" -ne 0 ]; then
	echo "== checks passed with warnings above =="
else
	echo "== switched state looks correct =="
fi
