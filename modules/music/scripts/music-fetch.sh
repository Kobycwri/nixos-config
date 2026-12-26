#!/usr/bin/env bash
# Fetch audio from YouTube Music (or any site yt-dlp supports) into the
# staging folder, then import it into the beets library MPD serves.
#
# `--audio-format best` keeps the source codec instead of re-encoding, and
# `--embed-metadata --embed-thumbnail` writes the tags and cover yt-dlp reads
# from the page. `--replace-in-metadata` drops the video words a page puts in
# the title ("Song (Official Music Video)"); beets matches by fingerprint, but
# the tags are all a scrobble carries when that lookup finds nothing. That
# regex is a subset of title_junk in music-common.sh; keep them in sync when a
# new video suffix needs cleaning. Import is
# non-interactive: `-s` imports one track at a time, `-q` never prompts, and
# `--quiet-fallback asis` keeps the yt-dlp tags when neither AcoustID nor
# MusicBrainz has a match instead of leaving the file behind. Beets'
# `import.move` (modules/music/default.nix) moves the files into ~/Music; `beet mbsync` then
# adds the MusicBrainz IDs for the new items that ListenBrainz needs.
set -euo pipefail

staging="${XDG_DOWNLOAD_DIR:-$HOME/Downloads}/ytmusic"
do_import=1

usage() {
	cat <<'EOF'
usage: music-fetch [--no-import] <url|search>...

  url      a YouTube Music song, album or playlist URL, or any other URL
           yt-dlp supports
  search   anything that is not a URL; the first YouTube result is downloaded

  -n, --no-import  download only; leave the files in the staging folder
EOF
}

targets=()
for arg in "$@"; do
	case $arg in
	-h | --help)
		usage
		exit 0
		;;
	-n | --no-import) do_import=0 ;;
	-*)
		echo "music-fetch: unknown option: $arg" >&2
		usage >&2
		exit 2
		;;
	*) targets+=("$arg") ;;
	esac
done

if [ "${#targets[@]}" -eq 0 ]; then
	usage >&2
	exit 2
fi

mkdir -p "$staging"
# Download into a fresh directory for this run: a file left by an earlier `-n`
# or a failed playlist in staging must not be swept into this import. The trap
# removes the directory only when it is empty, so files from a failed import
# stay for inspection and a successful import leaves nothing behind.
run_dir=$(mktemp -d "$staging/run.XXXXXX")
trap 'rmdir "$run_dir" 2>/dev/null || true' EXIT

download=()
for target in "${targets[@]}"; do
	case $target in
	http://* | https://*) download+=("$target") ;;
	*) download+=("ytsearch1:$target") ;;
	esac
done

# A watch URL that also names an album or playlist downloads only the song;
# a playlist-only URL still downloads the playlist.
if ! yt-dlp \
	--format bestaudio/best \
	--extract-audio \
	--audio-format best \
	--embed-metadata \
	--embed-thumbnail \
	--convert-thumbnails jpg \
	--replace-in-metadata title '(?i)(?:\s*[\(\[](?:(?:(?:official|lyrics?|music)\s+)*(?:video|audio|visuali[sz]er|mv|m/v|hd|hq|4k|lyrics?)|(?:(?:tv|anime)\s*(?:size|ver\.?|version)))[^\)\]]*[\)\]]|\s*[-–—]\s*(?:tv|anime)\s*(?:ver\.?|version|size)\s*[-–—]?\s*$)' "" \
	--no-playlist \
	--output "$run_dir/%(title)s [%(id)s].%(ext)s" \
	"${download[@]}"; then
	echo "music-fetch: download failed; removing partial files" >&2
	rm -rf -- "$run_dir"
	exit 1
fi

if [ "$do_import" -eq 0 ]; then
	# Keep the usual staging layout for a manual import; only this run's files
	# are in the run directory.
	find "$run_dir" -mindepth 1 -maxdepth 1 -exec mv -t "$staging" -- {} +
	echo "music-fetch: downloaded to $staging"
	exit 0
fi

# Snapshot the item IDs so only the items this import adds are synced. A range
# above the old maximum would miss an ID SQLite reuses after the highest item
# was deleted, and without a query mbsync re-fetches every linked item.
# `beet ls -f` takes a literal format string, so '$id' is not meant to expand.
# shellcheck disable=SC2016
if ! before_ids=$(beet ls -f '$id'); then
	echo "music-fetch: could not list the existing beets items" >&2
	exit 1
fi
if ! beet import -q -s --quiet-fallback asis "$run_dir"; then
	echo "music-fetch: import failed; check $run_dir before re-running" >&2
	exit 1
fi

declare -A seen=()
while IFS= read -r id; do
	if [ -n "$id" ]; then
		seen[$id]=1
	fi
done <<<"$before_ids"

new_ids=()
# shellcheck disable=SC2016
if after_ids=$(beet ls -f '$id'); then
	while IFS= read -r id; do
		if [ -n "$id" ] && [ -z "${seen[$id]:-}" ]; then
			new_ids+=("$id")
		fi
	done <<<"$after_ids"
else
	echo "music-fetch: beet ls failed after import; skipping mbsync" >&2
fi

# The files are already in the library, so a transient MusicBrainz failure must
# not turn a successful fetch into an error; music-retag can fill the IDs in.
# -M keeps them at the path the import chose even if mbsync gains album data.
if [ "${#new_ids[@]}" -gt 0 ]; then
	sync_failed=0
	for id in "${new_ids[@]}"; do
		if ! beet mbsync -M "id:$id"; then
			sync_failed=1
		fi
	done
	if [ "$sync_failed" -ne 0 ]; then
		echo "music-fetch: beet mbsync failed; MusicBrainz IDs can be filled by music-retag" >&2
	fi
fi

# The import moved the new files into ~/Music. Make them visible to the
# similarity keybind now; a failure here (for example before the first
# blissify init) must not turn a successful fetch into an error. The analysis
# database is in ~/.config/bliss-rs, which the agent sandbox does not see
# unless it is shared; skip the update when it is missing and let the timer
# handle the first scan instead of letting blissify fail on the absent config.
blissify_config="${XDG_CONFIG_HOME:-$HOME/.config}/bliss-rs/config.json"
blissify_db="${XDG_CONFIG_HOME:-$HOME/.config}/bliss-rs/songs.db"
if command -v blissify >/dev/null 2>&1; then
	if [ ! -f "$blissify_config" ] || [ ! -f "$blissify_db" ]; then
		echo "music-fetch: blissify database is not available; the blissify timer will analyze the new files" >&2
	elif ! blissify update; then
		echo "music-fetch: blissify update failed; the blissify timer will retry" >&2
	fi
fi

echo "music-fetch: imported into $HOME/Music"
