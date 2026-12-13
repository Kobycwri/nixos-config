#!/usr/bin/env bash
# Re-tag files that are already in the beets library, by fingerprint.
#
# music-fetch lets beets match a download against AcoustID and MusicBrainz, but
# files imported before that kept whatever title the video page had ("Song
# (Official Music Video)") and the channel name as the artist ("Artist /
# Official Channel"). This runs the same lookup over the existing library and
# rewrites the tags in place, without downloading anything again.
#
# A plain re-import cannot fix those files. The title suffix counts against the
# match, and beets scores the artist too, so even a recording AcoustID confirms
# lands around 0.17 -- above the 0.04 threshold that makes a recommendation
# "strong", which is the only level `-q` applies. Quiet mode then falls back to
# as-is and nothing changes. So this cleans the two junk suffixes first, then
# runs the import with that one threshold raised to 0.18 for the run only.
#
# 0.18 sits between the two cases on purpose: a fingerprint match adds track_id
# weight, so its distance stays below it even when the artist tag is wrong, while
# a text-only candidate with a clearly different artist stays above it and is
# skipped. The threshold is written into a temporary copy of the beets config,
# so music-fetch and normal imports keep beets' defaults.
#
# A MusicBrainz text-search candidate also carries a data_source penalty (0.5
# raw, weight 2 of a 9-point singleton maximum), which is 0.11 on its own --
# more than beets' 0.04 strong threshold. Left in, no text match could ever be
# strong, so the temporary copy zeroes that one weight. Fingerprint candidates
# keep their track_id weight, which is what makes them dominate.
#
# chroma's fingerprint lookups need an AcoustID application key, and the beets
# config is a home-manager symlink into /nix/store, which cannot hold a
# credential. The key is read from ~/.config/beets/acoustid-key instead and
# injected into this run's copy; without it chroma only logs a failed lookup.
#
# chroma accepts any AcoustID result scoring 0.5 or more, and a cover that
# reuses a released instrumental can score around 0.7 against the *original*
# recording (measured: 0.738 for a Chogakusei cover). Trusting those would link
# the cover to the original artist, so the fingerprint pass below asks AcoustID
# itself first and, only when the score is 0.95 or more, writes the recording's
# artist, title and MusicBrainz ID. Those items then need no import at all; the
# import below only handles the rest and keeps its 0.18 limit for text-only
# candidates.
#
# -C is required as well as -M: without --nocopy, beets treats this as a copy
# import and moves the item to the new artist path inside the library even with
# --nomove. Both off means no file operation and the tags are written in place.
#
# The default query is the items with no MusicBrainz recording ID: those are
# the ones a scrobbler cannot link, and a second run skips whatever matched.
# Pass a beets query to narrow it, or 'path::.*' for every item (for example
# after changing the matching rules). -n/--dry-run lists the items the default
# query would match and exits without writing anything.
#
# -L retags library items instead of importing paths, -s treats them as the
# singleton imports music-fetch creates, and -C -M leaves every file where it is.
# -q applies only confident matches and --quiet-fallback asis keeps the rest as
# they are, so the run is safe to repeat.
# `beet ls -f` takes a literal format string, so '$id' is not meant to expand.
# shellcheck disable=SC2016
set -euo pipefail

# Both patterns are anchored to the end (or to a bracketed suffix) so a real
# artist or title that merely contains one of these words is left alone.
artist_junk='s#[[:space:]]*(/| - )?[[:space:]]*(official[[:space:]]+channel|official|vevo|topic)[[:space:]]*$##I'
title_junk='s#[[:space:]]*[([]((official|lyrics?|music|cover)[[:space:]]+)*(video|audio|visuali[sz]er|mv|m/v|hd|hq|4k|lyrics?|cover)[^])]*[])]##Ig'
title_junk=$title_junk';s#[[:space:]]*[([]feat\.?[^])]*[])]##Ig'
title_junk=$title_junk';s#[[:space:]]*[([]ft\.?[^])]*[])]##Ig'
title_junk=$title_junk';s#^[[:space:]]*[0-9]+[[:space:]]*[.．][[:space:]]*##'

title_junk=$title_junk';s#[[:space:]]+[@＠]?[[:space:]]*歌ってみた.*$##Ig'
title_junk=$title_junk';s#[[:space:]]+[@＠]?[[:space:]]*歌いました.*$##Ig'
title_junk=$title_junk';s#[[:space:]]+[Cc]over([[:space:]]*[/／].*)?[[:space:]]*$##'
# A bare "... Music Video" / "... Official Audio" tail is video wording, not
# the song name. Anchored to the end so a title that merely contains it stays.
title_junk=$title_junk';s#[[:space:]]+(music|official)[[:space:]]+(video|audio|mv)[[:space:]]*$##I'

# A video page's artist tag is the channel plus every credited name, repeated
# ("BAND-MAID, BAND-MAID, 小鳩ミク"), and that duplicate string inflates the
# distance against MusicBrainz's single artist name. Exact repeats are dropped;
# the other names in a collaboration are kept.
dedupe_artists() {
	local IFS=,
	local -A seen=()
	local -a parts
	local part key out=""
	# read splits on the comma IFS without pathname-expanding the pieces, so a
	# tag containing `*` or `?` is kept literally.
	read -r -a parts <<<"$1"
	for part in "${parts[@]}"; do
		part=${part#"${part%%[![:space:]]*}"}
		part=${part%"${part##*[![:space:]]}"}
		[ -n "$part" ] || continue
		key=${part,,}
		[ -n "${seen[$key]:-}" ] && continue
		seen[$key]=1
		out+=${out:+, }$part
	done
	printf '%s' "$out"
}

case ${1:-} in
-n | --dry-run | --list)
	beet ls -f '$artist - $title' 'mb_trackid::^$'
	echo "music-retag: $(beet ls -f '$id' 'mb_trackid::^$' | wc -l) item(s) have no MusicBrainz ID; nothing changed"
	exit 0
	;;
esac

query=${1:-'mb_trackid::^$'}
missing_before=$(beet ls -f '$id' 'mb_trackid::^$' | wc -l)

if [ "$query" = 'mb_trackid::^$' ] && [ "$missing_before" -eq 0 ]; then
	echo "music-retag: every item already has a MusicBrainz ID"
	exit 0
fi

# Clean before matching, not after: the import reads these tags, and a title
# without the video suffix is one the matcher can recognise.
cleaned=0
while IFS=$'\t' read -r id artist title; do
	[ -n "$id" ] || continue
	new_artist=$(printf '%s\n' "$artist" | sed -E "$artist_junk")
	if [[ $new_artist == *,* ]]; then
		new_artist=$(dedupe_artists "$new_artist")
	fi
	new_title=$(printf '%s\n' "$title" | sed -E "$title_junk")
	# A whole-title decoration in corner brackets is removed by parameter
	# expansion, not a regular expression: sed has no non-greedy match, so
	# "【歌ってみた】 パラノイド 【kradness】" would lose the title to the last 】.
	if [[ $new_title == 【*】* ]]; then
		new_title=${new_title#*】}
	fi
	if [[ $new_title == *【*】 ]]; then
		new_title=${new_title%【*}
	fi
	# "Artist - Title" where the prefix is the item's own artist is the video
	# title convention, not part of the song name ("Jhariah - SASUKE").
	if [ -n "$new_artist" ] &&
		{ [[ $new_title =~ ^[[:space:]]*"$new_artist"[[:space:]]*(-|–|—)[[:space:]]*(.+)$ ]] ||
			[[ ${new_title,,} =~ ^[[:space:]]*"${new_artist,,}"[[:space:]]*(-|–|—)[[:space:]]*(.+)$ ]]; }; then
		new_title=${BASH_REMATCH[2]}
	fi
	# "Title - Artist feat. X" / "Title / Artist feat. X" / "Title/Artist":
	# drop the tail when it is a credit -- it starts with the artist name, or
	# with a name followed by a feat marker. A tail that is part of the title
	# ("Nirvana - Drain You ...", "Touhou - EastNewSound - ...") matches
	# neither, and a title with a second separator is safe for the same reason.
	if [[ $new_title =~ ^(.+)([[:space:]]*(-|/|／)[[:space:]]+)(.+)$ ]]; then
		head=${BASH_REMATCH[1]}
		tail=${BASH_REMATCH[4]}
		if [[ ${tail,,} == "${new_artist,,}"* ]] ||
			[[ $tail =~ ^[^[:space:]]+[[:space:]]+(feat|ft)(\.|[[:space:]]) ]]; then
			new_title=$head
		fi
	fi
	new_title=${new_title#"${new_title%%[![:space:]]*}"}
	new_title=${new_title%"${new_title##*[![:space:]]}"}
	# A pattern that ends up emptying a field keeps the original instead.
	[ -n "$new_artist" ] || new_artist=$artist
	[ -n "$new_title" ] || new_title=$title
	if [ "$new_artist" = "$artist" ] && [ "$new_title" = "$title" ]; then
		continue
	fi
	beet modify -y -M "id:$id" "artist=$new_artist" "title=$new_title" >/dev/null
	cleaned=$((cleaned + 1))
done < <(beet ls -f $'$id\t$artist\t$title' "$query")
echo "music-retag: cleaned video/channel junk from $cleaned item(s)"

key_file=${XDG_CONFIG_HOME:-$HOME/.config}/beets/acoustid-key

# Only a fingerprint AcoustID is sure about may change the tags that the
# matcher sees; chroma's own 0.5 threshold is too loose for that (see above).
if command -v fpcalc >/dev/null && [ -s "$key_file" ]; then
	python3 - "$key_file" "$query" <<'PY'
import json
import re
import subprocess
import sys
import time
import unicodedata
import urllib.error
import urllib.parse
import urllib.request

key_file, query = sys.argv[1], sys.argv[2]
with open(key_file) as fh:
    api_key = fh.read().strip()

listed = subprocess.run(
    ["beet", "ls", "-f", "$id\t$path\t$title", query],
    capture_output=True,
    text=True,
    check=True,
).stdout
rows = [line.split("\t", 2) for line in listed.splitlines() if line.count("\t") == 2]


def normalized(text):
    return re.sub(r"\W+", "", unicodedata.normalize("NFKC", text).lower())


hinted = 0
errors = 0
for item_id, path, item_title in rows:
    try:
        fingerprint = json.loads(
            subprocess.run(
                ["fpcalc", "-json", path], capture_output=True, text=True, check=True
            ).stdout
        )
        body = urllib.parse.urlencode(
            {
                "client": api_key,
                "duration": int(round(fingerprint["duration"])),
                "fingerprint": fingerprint["fingerprint"],
                "meta": "recordings",
                "format": "json",
            }
        ).encode()
        with urllib.request.urlopen(
            "https://api.acoustid.org/v2/lookup", data=body, timeout=20
        ) as response:
            result = json.load(response)
    except urllib.error.HTTPError as error:
        if error.code == 400:
            print(
                "music-retag: AcoustID rejected the key in ~/.config/beets/acoustid-key",
                file=sys.stderr,
            )
            break
        errors += 1
        time.sleep(0.4)
        continue
    except Exception:
        errors += 1
        time.sleep(0.4)
        continue
    time.sleep(0.4)
    results = result.get("results") or []
    if not results or results[0].get("score", 0) < 0.95:
        continue
    wanted = normalized(item_title)
    recording = next(
        (
            rec
            for rec in results[0].get("recordings") or []
            if rec.get("title") and normalized(rec["title"]) in wanted
        ),
        None,
    )
    if recording is None:
        continue
    artist = ", ".join(
        name["name"] for name in recording.get("artists") or [] if name.get("name")
    )
    if not artist:
        continue
    subprocess.run(
        [
            "beet",
            "modify",
            "-y",
            "-M",
            f"id:{item_id}",
            f"artist={artist}",
            f"title={recording['title']}",
            f"mb_trackid={recording['id']}",
        ],
        check=False,
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    hinted += 1

if errors:
    print(f"music-retag: {errors} AcoustID lookup(s) failed", file=sys.stderr)
print(
    f"music-retag: {hinted} item(s) had a 0.95+ AcoustID fingerprint; "
    "artist, title and MusicBrainz ID set from its recording"
)
PY
fi

# The retag gets its own copy of the config so the raised threshold does not
# leak into music-fetch or a plain `beet import`. BEETSDIR is where beets looks
# for config.yaml, and it has no flag that prints the loaded path.
config_path=${BEETSDIR:-${XDG_CONFIG_HOME:-$HOME/.config}/beets}/config.yaml
if [ ! -f "$config_path" ]; then
	echo "music-retag: could not find the beets config" >&2
	exit 1
fi
loose_config=$(mktemp)
trap 'rm -f "$loose_config"' EXIT
cp "$config_path" "$loose_config"
if ! grep -q '^match:' "$loose_config"; then
	printf '\nmatch:\n    strong_rec_thresh: 0.18\n    distance_weights:\n        data_source: 0.0\n' >>"$loose_config"
else
	if grep -q '^[[:space:]]*strong_rec_thresh:' "$loose_config"; then
		sed -i -E 's/^([[:space:]]*)strong_rec_thresh:.*/\1strong_rec_thresh: 0.18/' "$loose_config"
	else
		sed -i '/^match:/a\    strong_rec_thresh: 0.18' "$loose_config"
	fi
	if grep -q '^[[:space:]]*distance_weights:' "$loose_config"; then
		if grep -q '^[[:space:]]*data_source:' "$loose_config"; then
			sed -i -E 's/^([[:space:]]*)data_source:.*/\1data_source: 0.0/' "$loose_config"
		else
			sed -i '/^[[:space:]]*distance_weights:/a\        data_source: 0.0' "$loose_config"
		fi
	else
		sed -i '/^match:/a\    distance_weights:\n        data_source: 0.0' "$loose_config"
	fi
fi

if [ -s "$key_file" ] && ! grep -q '^acoustid:' "$loose_config"; then
	printf 'acoustid:\n    apikey: %s\n' "$(tr -d '[:space:]' <"$key_file")" >>"$loose_config"
fi

echo "music-retag: $missing_before item(s) have no MusicBrainz ID; matching $query"
beet -c "$loose_config" import -L -s -C -M -q --quiet-fallback asis "$query"

# The reimport rewrites the tags; this fills in the MusicBrainz IDs that go with
# them, which is what ListenBrainz groups a listen by. A transient MusicBrainz
# failure must not look like a failed retag: the tags are already rewritten, and
# the summary below still counts what is missing.
if ! beet mbsync "$query"; then
	echo "music-retag: beet mbsync failed; a later run will fill in the IDs" >&2
fi

missing_after=$(beet ls -f '$id' 'mb_trackid::^$' | wc -l)
echo "music-retag: $missing_after item(s) still have no MusicBrainz ID (was $missing_before)"
