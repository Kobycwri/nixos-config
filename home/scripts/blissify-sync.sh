#!/usr/bin/env bash
# Keep blissify's analysis database in step with MPD's library. The first run,
# or a run where config.json or songs.db is missing, initializes it (a full
# analysis of ~/Music); later runs only analyze paths that MPD reports and the
# database does not have yet, which is why the timer can run daily.
#
# systemd does not inherit the login shell's PATH, so the unit sets BLISSIFY to
# the store path; running the script by hand falls back to the profile's copy.
set -euo pipefail

blissify="${BLISSIFY:-blissify}"
music_dir="${XDG_MUSIC_DIR:-$HOME/Music}"
config_dir="${XDG_CONFIG_HOME:-$HOME/.config}/bliss-rs"
config="$config_dir/config.json"
db="$config_dir/songs.db"

if [ -f "$config" ] && [ -f "$db" ]; then
	exec "$blissify" update
fi

exec "$blissify" init "$music_dir"
