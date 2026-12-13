#!/usr/bin/env bash
# Re-tag files that are already in the beets library, by fingerprint.
#
# music-fetch lets beets match a download against AcoustID and MusicBrainz, but
# files imported before that kept whatever title the video page had ("Song
# (Official Music Video)"), which neither ListenBrainz nor Last.fm can map.
# This runs the same lookup over the existing library and rewrites the tags in
# place, without downloading anything again.
#
# The default query is the items with no MusicBrainz recording ID: those are
# the ones a scrobbler cannot link, and a second run skips whatever matched.
# Pass a beets query to narrow it, or 'path::.*' for every item (for example
# after changing the matching rules). -n/--dry-run lists the items the default
# query would match and exits without writing anything.
#
# -L retags library items instead of importing paths, -s treats them as the
# singleton imports music-fetch creates, and -M leaves every file where it is.
# -q applies only confident matches and --quiet-fallback asis keeps the rest as
# they are, so the run is safe to repeat.
# `beet ls -f` takes a literal format string, so '$id' is not meant to expand.
# shellcheck disable=SC2016
set -euo pipefail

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

echo "music-retag: $missing_before item(s) have no MusicBrainz ID; matching $query"

beet import -L -s -M -q --quiet-fallback asis "$query"

# The reimport rewrites the tags; this fills in the MusicBrainz IDs that go with
# them, which is what ListenBrainz groups a listen by.
beet mbsync

missing_after=$(beet ls -f '$id' 'mb_trackid::^$' | wc -l)
echo "music-retag: $missing_after item(s) still have no MusicBrainz ID (was $missing_before)"
