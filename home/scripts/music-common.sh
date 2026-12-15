#!/usr/bin/env bash
# Shared by music-retag.sh and scripts/test-scripts.sh. Sourced, not run: the
# patterns below rewrite the video-page junk that yt-dlp copied into the tags,
# and keeping them here means the tests exercise the same code the retag runs.
#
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
# A TV-size / anime-version marker is release wording, not the song name; it
# appears either in brackets ("(TV size)") or as an "-Anime ver.-" tail.
title_junk=$title_junk';s#[[:space:]]*[([](tv[[:space:]]*(size|ver\.?|version)|anime[[:space:]]*(ver\.?|version|size))[^])]*[])]##Ig'
title_junk=$title_junk';s#[[:space:]]*[-–—][[:space:]]*(anime|tv)[[:space:]]*(ver\.?|version|size)[[:space:]]*[-–—]?[[:space:]]*$##Ig'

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

clean_artist() {
	local artist=$1 cleaned
	cleaned=$(printf '%s\n' "$artist" | sed -E "$artist_junk")
	if [[ $cleaned == *,* ]]; then
		cleaned=$(dedupe_artists "$cleaned")
	fi
	printf '%s' "$cleaned"
}

# The artist argument is the already-cleaned artist: it is what decides whether
# a "Artist - Title" prefix or a "Title - Artist feat. X" tail is a credit.
clean_title() {
	local title=$1 artist=$2 cleaned head tail
	cleaned=$(printf '%s\n' "$title" | sed -E "$title_junk")
	# A whole-title decoration in corner brackets is removed by parameter
	# expansion, not a regular expression: sed has no non-greedy match, so
	# "【歌ってみた】 パラノイド 【kradness】" would lose the title to the last 】.
	if [[ $cleaned == 【*】* ]]; then
		cleaned=${cleaned#*】}
	fi
	if [[ $cleaned == *【*】 ]]; then
		cleaned=${cleaned%【*}
	fi
	# "Artist - Title" where the prefix is the item's own artist is the video
	# title convention, not part of the song name ("Jhariah - SASUKE").
	if [ -n "$artist" ] &&
		{ [[ $cleaned =~ ^[[:space:]]*"$artist"[[:space:]]*(-|–|—)[[:space:]]*(.+)$ ]] ||
			[[ ${cleaned,,} =~ ^[[:space:]]*"${artist,,}"[[:space:]]*(-|–|—)[[:space:]]*(.+)$ ]]; }; then
		cleaned=${BASH_REMATCH[2]}
	fi
	# "Title - Artist feat. X" / "Title / Artist feat. X" / "Title/Artist":
	# drop the tail when it is a credit -- it starts with the artist name, or
	# with a name followed by a feat marker. A tail that is part of the title
	# ("Nirvana - Drain You ...", "Touhou - EastNewSound - ...") matches
	# neither, and a title with a second separator is safe for the same reason.
	if [[ $cleaned =~ ^(.+)([[:space:]]*(-|/|／)[[:space:]]+)(.+)$ ]]; then
		head=${BASH_REMATCH[1]}
		tail=${BASH_REMATCH[4]}
		if [[ ${tail,,} == "${artist,,}"* ]] ||
			[[ $tail =~ ^[^[:space:]]+[[:space:]]+(feat|ft)(\.|[[:space:]]) ]]; then
			cleaned=$head
		fi
	fi
	cleaned=${cleaned#"${cleaned%%[![:space:]]*}"}
	cleaned=${cleaned%"${cleaned##*[![:space:]]}"}
	printf '%s' "$cleaned"
}
