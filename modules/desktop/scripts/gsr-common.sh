#!/bin/sh
# Shared by gsr-toggle.sh (SUPER+F9) and gsr-clip.sh (SUPER+F10). Sourced, not
# run: both scripts have to agree on the socket, the clip length and the
# capture settings, and one copy cannot drift from itself.
#
# The values below are read by the scripts that source this file, which ShellCheck
# cannot see when it lints this file on its own.
# shellcheck disable=SC2034

# The socket, log and lock all live in the session runtime directory: it is
# per-user, already exists in a Hyprland session, and a keybind can therefore
# start the recorder and a second keybind find it again without a pid file. A
# fixed path in /tmp would be shared with every other account on the machine,
# and gsr-toggle.sh unlinks the socket before starting, so guessing a location
# when the variable is missing would be worse than refusing to run.
if [ -z "${XDG_RUNTIME_DIR:-}" ]; then
	printf 'gsr: XDG_RUNTIME_DIR is unset; run this from the Hyprland session\n' >&2
	exit 1
fi
gsr_socket="$XDG_RUNTIME_DIR/gsr.sock"

# Where clips land. gpu-screen-recorder names the files itself
# (Replay_<date>_<time>.mp4), so nothing here has to invent a name.
gsr_dir="$HOME/Videos/Clips"

# How much of the buffer SUPER+F10 saves. The buffer itself is also 30 s (see
# -r below), so F10 saves the whole buffer: long enough to cover the build up to
# a play and short enough to review. At the bitrate below it is roughly 45 MB.
gsr_clip_seconds=30

# The output to record. Hyprland cannot read a shell variable, so
# modules/desktop/hyprland.lua names this same screen in its `hl.monitor`
# call: changing monitors means editing both files. scripts/check.sh fails when
# the two values disagree; gsr_check_monitor reports the half-done case at run
# time instead of leaving it to the recorder's own error, and
# `gpu-screen-recorder --list-monitors` prints the names accepted here.
gsr_monitor="HDMI-A-1"

# Capture settings for this machine: GTX 1660 SUPER (Turing NVENC), a single
# 4K@60 HDMI output, Ryzen 5 3500X.
#
#   -w $gsr_monitor
#                  the output above. Capturing by name goes through
#                  gsr-kms-server (the setcap wrapper the NixOS module installs
#                  in /run/wrappers/bin), so there is no portal dialog to
#                  click, no permission to grant, and a fullscreen game is
#                  captured exactly as it is scanned out.
#   -s 1920x1080   the panel is 4K, but encoding 4K60 while this GPU is also
#                  rendering the same 4K game is what costs frames. 1080p is
#                  exactly half of 3840x2160, so it scales cleanly, is the size
#                  Discord/upload sites/editors handle without a transcode, and
#                  is a quarter of the pixels to encode.
#   -f 60          matches the 60 Hz panel. Encoding faster only buys bitrate
#                  that the display cannot show.
#   -k hevc        the Turing NVENC path: `--info` lists hevc as supported, and
#                  it gets h264's quality at roughly 60% of the size (or more
#                  quality at the same size). VLC, mpv, QuickTime and
#                  hardware-decoding browsers all play it. The Vulkan encoder is
#                  deliberately not used: it is still marked experimental, and
#                  here it overshot the bitrate target by ~3x on the same scene.
#   -bm cbr        constant bitrate, which the man page recommends for a replay
#                  buffer: a busy scene cannot make the buffer's RAM use spike,
#                  and nvenc pads an idle scene instead of starving it.
#   -q 12000       in cbr mode this is kbit/s. 12 Mbit/s is a generous HEVC
#                  budget at 1080p60, and it caps the 30 s buffer below at
#                  ~45 MB.
#   -cursor yes    the pointer is in the clip. Screen recordings of a game are
#                  easier to follow with it, and `-cursor no` (or `-cursor
#                  stealth`) is a one-word change if it ever gets in the way.
#   -a "$gsr_audio"  all application audio except MPD, mixed with the default
#                  microphone, so game sound and a voice chat are in the clip
#                  but the music MPD plays is not; see gsr_audio below.
#                  `gpu-screen-recorder --list-application-audio` prints the
#                  names available in the session.
#   -ac opus -ab 128
#                  Opus at 128 kbit/s is transparent for game audio and voice
#                  chat, and roughly 40% smaller than AAC at the bitrate that
#                  was needed to match it. It is a little unusual inside mp4:
#                  VLC, mpv and FFmpeg-based tools play it, while some editors
#                  and phones do not. Drop to `-ac aac -ab 160` if a clip ever
#                  needs to open somewhere stubborn.

#   -r 30          a 30 s replay buffer, the same length SUPER+F10 saves, so the
#                  clip is the whole buffer; there is no longer 60 s of history
#                  to save by hand. The encoded buffer stays in RAM.
#   -c mp4         what phones, browsers, upload sites and editors expect. This
#                  FFmpeg (9.x) records mp4 in hybrid fragmented mode, so a
#                  killed recorder still leaves a playable file; a clean stop
#                  converts it to a regular mp4.
#
# Audio: every application except MPD, mixed with the default microphone. MPD's
# PipeWire output sets its application name to "Music Player Daemon", which is
# the name gpu-screen-recorder matches case-insensitively, so the music MPD
# plays stays out of the clip. The `|` mixes both sources into one audio track.
# This stays out of gsr_opts because the name has spaces and is passed as one
# quoted argument in gsr-toggle.sh.
gsr_audio="app-inverse:Music Player Daemon|default_input"
gsr_opts="-w $gsr_monitor -s 1920x1080 -f 60 -k hevc -bm cbr -q 12000 -cursor yes -ac opus -ab 128 -r 30 -c mp4"

# A keybind has no terminal, so state is reported with notify-send. It is
# non-fatal everywhere: a missing notification must not fail a save that already
# worked.
gsr_notify() {
	notify-send -a "Screen Recorder" "$@" 2>/dev/null || true
}

# True while this user's recorder is listening on the socket. That is both the
# "is it running" test and the readiness check, because gpu-screen-recorder
# creates the socket only once it is actually capturing.
gsr_running() {
	gsr-cli -ipc "$gsr_socket" status >/dev/null 2>&1
}

# Fail with the names that do exist, rather than letting the recorder exit with
# a log line about a missing output. hyprctl only answers inside the session,
# which is where a keybind runs; when it cannot be reached the recorder's own
# error is reported instead of blocking the start.
gsr_check_monitor() {
	command -v hyprctl >/dev/null 2>&1 || return 0
	monitors=$(hyprctl monitors 2>/dev/null) || return 0
	[ -n "$monitors" ] || return 0
	printf '%s\n' "$monitors" | grep -q "^Monitor $gsr_monitor " && return 0
	gsr_notify -u critical "Replay buffer" \
		"No output named $gsr_monitor (have: $(printf '%s\n' "$monitors" | sed -n 's/^Monitor \([^ ]*\) .*/\1/p' | tr '\n' ' '))"
	return 1
}
