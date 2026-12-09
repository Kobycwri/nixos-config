#!/bin/sh
# Shared by gsr-toggle.sh (SUPER+F9) and gsr-clip.sh (SUPER+F10). Sourced, not
# run: both scripts have to agree on the socket, the clip length and the
# capture settings, and one copy cannot drift from itself.
#
# The values below are read by the scripts that source this file, which ShellCheck
# cannot see when it lints this file on its own.
# shellcheck disable=SC2034

# The IPC socket gpu-screen-recorder listens on. gsr-cli needs an absolute
# path, and XDG_RUNTIME_DIR is per-user and already exists in a Hyprland
# session, so a keybind can start the recorder and a second keybind can find it
# again without a pid file.
gsr_socket="${XDG_RUNTIME_DIR:-/tmp}/gsr.sock"

# Where clips land. gpu-screen-recorder names the files itself
# (Replay_<date>_<time>.mp4), so nothing here has to invent a name.
gsr_dir="$HOME/Videos/Clips"

# How much of the buffer SUPER+F10 saves. 30 s is long enough to cover the build
# up to a play ("the last minute" is mostly waiting) and short enough to review,
# and at the bitrate below it is roughly 45 MB.
gsr_clip_seconds=30

# Capture settings for this machine: GTX 1660 SUPER (Turing NVENC), a single
# 4K@60 HDMI output, Ryzen 5 3500X.
#
#   -w HDMI-A-1    the one monitor `gpu-screen-recorder --list-monitors` prints.
#                  Capturing by name goes through gsr-kms-server (the setcap
#                  wrapper the NixOS module installs in /run/wrappers/bin), so
#                  there is no portal dialog to click, no permission to grant,
#                  and a fullscreen game is captured exactly as it is scanned
#                  out.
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
#                  budget at 1080p60, and it caps the buffer at ~90 MB for the
#                  minute below.
#   -a default_output
#                  the desktop mix, so game sound and a voice chat are both in
#                  the clip. Add `-a default_input` to record the microphone
#                  too; drop the option for a silent clip.
#   -ac opus -ab 128
#                  Opus at 128 kbit/s is transparent for game audio and voice
#                  chat, and roughly 40% smaller than AAC at the bitrate that
#                  was needed to match it. It is a little unusual inside mp4:
#                  VLC, mpv and FFmpeg-based tools play it, while some editors
#                  and phones do not. Drop to `-ac aac -ab 160` if a clip ever
#                  needs to open somewhere stubborn.

#   -r 60          a minute of buffer. SUPER+F10 takes the last 30 s of it, and
#                  a longer moment can still be saved by hand with
#                  `gsr-cli -ipc "$XDG_RUNTIME_DIR/gsr.sock" save-replay 60`.
#   -c mp4         what phones, browsers, upload sites and editors expect. This
#                  FFmpeg (9.x) records mp4 in hybrid fragmented mode, so a
#                  killed recorder still leaves a playable file; a clean stop
#                  converts it to a regular mp4.
gsr_opts="-w HDMI-A-1 -s 1920x1080 -f 60 -k hevc -bm cbr -q 12000 -cursor yes -a default_output -ac opus -ab 128 -r 60 -c mp4"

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
