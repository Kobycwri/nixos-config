#!/usr/bin/env bash
# Fetch audio from YouTube Music (or any site yt-dlp supports) into the
# staging folder, then import it into the beets library MPD serves.
#
# `--audio-format best` keeps the source codec instead of re-encoding, and
# `--embed-metadata --embed-thumbnail` writes the tags and cover yt-dlp reads
# from the page. `--replace-in-metadata` drops the video words a page puts in
# the title ("Song (Official Music Video)"); beets matches by fingerprint, but
# the tags are all a scrobble carries when that lookup finds nothing. Import is
# non-interactive: `-s` imports one track at a time, `-q` never prompts, and
# `--quiet-fallback asis` keeps the yt-dlp tags when neither AcoustID nor
# MusicBrainz has a match instead of leaving the file behind. Beets'
# `import.move` (music.nix) moves the files into ~/Music; `beet mbsync` then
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
	--output "$staging/%(title)s [%(id)s].%(ext)s" \
	"${download[@]}"; then
	echo "music-fetch: download failed; removing partial files" >&2
	find "$staging" -maxdepth 1 -type f \( -name '*.part*' -o -name '*.ytdl' \) -delete
	exit 1
fi

if [ "$do_import" -eq 0 ]; then
	echo "music-fetch: downloaded to $staging"
	exit 0
fi

# Item IDs increase with every import, so a range above the old maximum selects
# only the items this import added. Without a query, mbsync re-fetches every
# linked item in the library from MusicBrainz on each fetch.
# `beet ls -f` takes a literal format string, so '$id' is not meant to expand.
# shellcheck disable=SC2016
last_id=$(beet ls -f '$id' | sort -n | tail -n 1)
if ! beet import -q -s --quiet-fallback asis "$staging"; then
	echo "music-fetch: import failed; check $staging before re-running" >&2
	exit 1
fi

# The files are already in the library, so a transient MusicBrainz failure must
# not turn a successful fetch into an error; music-retag can fill the IDs in.
# -M keeps them at the path the import chose even if mbsync gains album data.
last_id=${last_id:-0}
if ! beet mbsync -M "id:$((last_id + 1)).."; then
	echo "music-fetch: beet mbsync failed; MusicBrainz IDs can be filled by music-retag" >&2
fi

# The import moved the new files into ~/Music. Make them visible to the
# similarity keybind now; a failure here (for example before the first
# blissify init) must not turn a successful fetch into an error.
if command -v blissify >/dev/null 2>&1; then
	if ! blissify update; then
		echo "music-fetch: blissify update failed; the blissify timer will retry" >&2
	fi
fi

echo "music-fetch: imported into $HOME/Music"
