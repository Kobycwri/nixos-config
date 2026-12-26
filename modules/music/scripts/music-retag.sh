#!/usr/bin/env bash
# Re-tag files that are already in the beets library, by fingerprint.
#
# music-fetch lets beets match a download against AcoustID and MusicBrainz, but
# files imported before that kept whatever title the video page had ("Song
# (Official Music Video)") and the channel name as the artist ("Artist /
# Official Channel"). This cleans those junk suffixes, then asks AcoustID for
# each targeted item's fingerprint and rewrites the tags in place, without
# downloading anything again.
#
# `beet import -L -s` must not be used here: beets' singleton importer deletes
# the existing row and re-adds the item with a new ID, and its loose matching
# also accepted a wrong remix match (item 1912 in the 2026-12-19 run). Every
# update goes through `beet modify` or `beet mbsync -M` instead, which keep the
# item ID and leave the file where it is. The library database is copied to
# library.db.pre-music-retag.bak before the first change.
#
# chroma's fingerprint lookups need an AcoustID application key, and the beets
# config is a home-manager symlink into /nix/store, which cannot hold a
# credential. The key is read from ~/.config/beets/acoustid-key instead. The
# fingerprint pass below asks AcoustID itself and, only when the score is 0.95
# or more and the recording title matches the item, writes the recording's
# artist, title and MusicBrainz ID. Items without such a match keep their tags.
# `beet mbsync -M` then fills the release fields from the recording ID without
# moving files.
#
# The default query is the items with no MusicBrainz recording ID: those are
# the ones a scrobbler cannot link, and a second run skips whatever matched.
# Pass a beets query to narrow it, or 'path::.*' for every item (for example
# after changing the cleaners). -n/--dry-run lists the items the query (the
# default one unless given) would match and exits without writing anything.
# `beet ls -f` takes a literal format string, so '$id' is not meant to expand.
# shellcheck disable=SC2016
set -euo pipefail

# The junk patterns and the two cleaners live in music-common.sh so they can be
# tested without beets, a library or a network. `script_dir` is ~/.scripts when
# the script is run from the profile link, and the flake's store copy when the
# music-retag wrapper execs it.
script_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd) || exit 1
# shellcheck source=modules/music/scripts/music-common.sh
. "$script_dir/music-common.sh"

usage() {
	cat <<'EOF'
usage: music-retag [--dry-run] [beets-query]

  -n, --dry-run, --list  list the matching items and change nothing
  -h, --help             show this help

  The default query is 'mb_trackid::^$'. Pass a beets query to narrow the run,
  or 'path::.*' to retag every item.
EOF
}

query=
query_set=0
dry_run=0
for arg in "$@"; do
	case $arg in
	-h | --help)
		usage
		exit 0
		;;
	-n | --dry-run | --list) dry_run=1 ;;
	-*)
		echo "music-retag: unknown option: $arg" >&2
		usage >&2
		exit 2
		;;
	*)
		if [ "$query_set" -eq 1 ]; then
			echo "music-retag: expected at most one query" >&2
			usage >&2
			exit 2
		fi
		query=$arg
		query_set=1
		;;
	esac
done
query=${query:-'mb_trackid::^$'}

# `beet ls` exits non-zero on an invalid query or a broken database and prints
# the reason. Run it in a command substitution so that `set -e` stops the
# script, instead of a process substitution turning the error into an empty
# result.
beet_ls() {
	local out
	if ! out=$(beet ls "$@"); then
		echo "music-retag: beet ls failed" >&2
		exit 1
	fi
	printf '%s' "$out"
}

if [ "$dry_run" -eq 1 ]; then
	listing=$(beet_ls -f $'$id\t$artist - $title' "$query")
	count=0
	if [ -n "$listing" ]; then
		printf '%s\n' "$listing"
		count=$(printf '%s\n' "$listing" | wc -l)
	fi
	if [ "$query" = 'mb_trackid::^$' ]; then
		echo "music-retag: $count item(s) have no MusicBrainz ID; nothing changed"
	else
		echo "music-retag: $count item(s) match $query; nothing changed"
	fi
	exit 0
fi

# The cleaners live in music-common.sh; the comments explaining each pattern
# and the corner-bracket/credit special cases are there too.
clean_row() {
	local id=$1 artist=$2 title=$3 new_artist new_title
	new_artist=$(clean_artist "$artist")
	new_title=$(clean_title "$title" "$new_artist")
	# A pattern that ends up emptying a field keeps the original instead.
	[ -n "$new_artist" ] || new_artist=$artist
	[ -n "$new_title" ] || new_title=$title
	if [ "$new_artist" = "$artist" ] && [ "$new_title" = "$title" ]; then
		return 1
	fi
	if ! beet modify -y -M "id:$id" "artist=$new_artist" "title=$new_title" >/dev/null; then
		echo "music-retag: beet modify failed for id:$id" >&2
		exit 1
	fi
}

missing_ids=$(beet_ls -f '$id' 'mb_trackid::^$')
missing_before=0
if [ -n "$missing_ids" ]; then
	missing_before=$(printf '%s\n' "$missing_ids" | wc -l)
fi

if [ "$query" = 'mb_trackid::^$' ] && [ "$missing_before" -eq 0 ]; then
	echo "music-retag: every item already has a MusicBrainz ID"
	exit 0
fi

target_ids_raw=$(beet_ls -f '$id' "$query")
target_ids=()
if [ -n "$target_ids_raw" ]; then
	mapfile -t target_ids <<<"$target_ids_raw"
fi
if [ "${#target_ids[@]}" -eq 0 ]; then
	echo "music-retag: no items match $query"
	exit 0
fi

declare -A target=()
for id in "${target_ids[@]}"; do
	[ -n "$id" ] || continue
	target[$id]=1
done

# Every write below uses `beet modify` or `beet mbsync` and keeps the item ID.
# Back up the database before the first change so a bad run can be rolled back.
config_path=${BEETSDIR:-${XDG_CONFIG_HOME:-$HOME/.config}/beets}/config.yaml
library_path=$HOME/.local/share/beets/library.db
if [ -f "$config_path" ]; then
	configured=$(sed -n 's/^library:[[:space:]]*//p' "$config_path" | tail -n 1)
	case $configured in
	\~/*) library_path=$HOME/${configured#\~/} ;;
	"") ;;
	*) library_path=$configured ;;
	esac
fi
if [ ! -f "$library_path" ]; then
	echo "music-retag: library database not found at $library_path" >&2
	exit 1
fi
backup_path=$library_path.pre-music-retag.bak
if command -v python3 >/dev/null 2>&1; then
	if ! python3 - "$library_path" "$backup_path" <<'PY'
import sqlite3
import sys

src = sqlite3.connect(sys.argv[1])
dst = sqlite3.connect(sys.argv[2])
try:
    src.backup(dst)
finally:
    dst.close()
    src.close()
PY
	then
		echo "music-retag: could not back up $library_path to $backup_path" >&2
		exit 1
	fi
elif ! cp -- "$library_path" "$backup_path"; then
	echo "music-retag: could not back up $library_path to $backup_path" >&2
	exit 1
fi
echo "music-retag: backed up library database to $backup_path"

# Clean before matching: the fingerprint pass reads these tags, and a title
# without the video suffix is one AcoustID can recognise.
cleaned=0
clean_rows=$(beet_ls -f $'$id\t$artist\t$title' "$query")
while IFS=$'\t' read -r id artist title; do
	[ -n "$id" ] || continue
	if clean_row "$id" "$artist" "$title"; then
		cleaned=$((cleaned + 1))
	fi
done <<<"$clean_rows"
echo "music-retag: cleaned video/channel junk from $cleaned item(s)"

key_file=${XDG_CONFIG_HOME:-$HOME/.config}/beets/acoustid-key

# Only a fingerprint AcoustID is sure about may change the tags that the
# matcher sees; chroma's own 0.5 threshold is too loose for that (see above).
if [ -s "$key_file" ] && command -v fpcalc >/dev/null && command -v python3 >/dev/null; then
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

try:
    listed = subprocess.run(
        ["beet", "ls", "-f", "$id\t$path\t$title", query],
        capture_output=True,
        text=True,
        check=True,
    ).stdout
except subprocess.CalledProcessError:
    print("music-retag: beet ls failed", file=sys.stderr)
    sys.exit(1)
rows = [line.split("\t", 2) for line in listed.splitlines() if line.count("\t") == 2]


def normalized(text):
    return re.sub(r"\W+", "", unicodedata.normalize("NFKC", text).lower())


def acoustid_lookup(body):
    # 429 and 503 are normal when a long run meets the rate limit; retry with
    # a short backoff instead of losing the item. 400 means the key is wrong.
    delay = 1.0
    for attempt in range(3):
        try:
            with urllib.request.urlopen(
                "https://api.acoustid.org/v2/lookup", data=body, timeout=20
            ) as response:
                return json.load(response)
        except urllib.error.HTTPError as error:
            if error.code == 400 or attempt == 2 or error.code not in (429, 503):
                raise
            wait = delay
            retry_after = error.headers.get("Retry-After") if error.headers else None
            if retry_after and retry_after.strip().isdigit():
                wait = min(float(retry_after), 30.0)
            time.sleep(wait)
            delay *= 2


hinted = 0
errors = 0
update_errors = 0
failed = []
update_failed = []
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
        result = acoustid_lookup(body)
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
        recording_id = recording.get("id")
        if not recording_id:
            continue
        artist = ", ".join(
            name["name"] for name in recording.get("artists") or [] if name.get("name")
        )
        if not artist:
            continue
        changed = subprocess.run(
            [
                "beet",
                "modify",
                "-y",
                "-M",
                f"id:{item_id}",
                f"artist={artist}",
                f"title={recording['title']}",
                f"mb_trackid={recording_id}",
            ],
            check=False,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
        )
        if changed.returncode == 0:
            hinted += 1
        else:
            update_errors += 1
            update_failed.append(item_id)
    except urllib.error.HTTPError as error:
        if error.code == 400:
            print(
                "music-retag: AcoustID rejected the key in ~/.config/beets/acoustid-key",
                file=sys.stderr,
            )
            break
        errors += 1
        failed.append(item_id)
    except Exception:
        errors += 1
        failed.append(item_id)

if errors:
    print(
        f"music-retag: {errors} AcoustID lookup(s) failed for item(s): "
        + ", ".join(failed),
        file=sys.stderr,
    )
if update_errors:
    print(
        f"music-retag: {update_errors} tag update(s) failed for item(s): "
        + ", ".join(update_failed),
        file=sys.stderr,
    )
print(
    f"music-retag: {hinted} item(s) had a 0.95+ AcoustID fingerprint; "
    "artist, title and MusicBrainz ID set from its recording"
)
PY
elif [ -s "$key_file" ]; then
	echo "music-retag: fpcalc or python3 is missing; skipping the AcoustID fingerprint pass" >&2
else
	echo "music-retag: no AcoustID key in $key_file; skipping the AcoustID fingerprint pass" >&2
fi

# The AcoustID pre-pass writes the recording ID for matched items; mbsync
# fills in the release fields that go with it. For the default query those
# items no longer match mb_trackid::^$, so syncing $query would skip exactly
# what this run changed. Sync the targeted items that now have an ID one at a
# time; a custom query still matches its items, so one sync covers them all.
# -M leaves the files where they are. A transient MusicBrainz failure must not
# look like a failed retag: the tags are already rewritten, and the summary
# below still counts what is missing.
sync_failed=0
if [ "$query" = 'mb_trackid::^$' ]; then
	id_rows=$(beet_ls -f $'$id\t$mb_trackid')
	while IFS=$'\t' read -r id mb_trackid; do
		[ -n "$id" ] || continue
		[ -n "${target[$id]:-}" ] || continue
		[ -n "$mb_trackid" ] || continue
		if ! beet mbsync -M "id:$id"; then
			sync_failed=1
		fi
	done <<<"$id_rows"
elif ! beet mbsync -M "$query"; then
	sync_failed=1
fi
if [ "$sync_failed" -ne 0 ]; then
	echo "music-retag: beet mbsync failed; a later run will fill in the IDs" >&2
fi

# mbsync can bring back the release's own version wording (MusicBrainz has
# "Deal with the devil (TV size)"), so clean the same items once more.
post_cleaned=0
post_rows=$(beet_ls -f $'$id\t$artist\t$title')
while IFS=$'\t' read -r id artist title; do
	[ -n "$id" ] || continue
	[ -n "${target[$id]:-}" ] || continue
	if clean_row "$id" "$artist" "$title"; then
		post_cleaned=$((post_cleaned + 1))
	fi
done <<<"$post_rows"
if [ "$post_cleaned" -gt 0 ]; then
	echo "music-retag: re-cleaned version/video wording on $post_cleaned item(s) after matching"
fi

missing_after_ids=$(beet_ls -f '$id' 'mb_trackid::^$')
missing_after=0
if [ -n "$missing_after_ids" ]; then
	missing_after=$(printf '%s\n' "$missing_after_ids" | wc -l)
fi
echo "music-retag: $missing_after item(s) still have no MusicBrainz ID (was $missing_before)"
