#!/usr/bin/env bash
# Sourced by freebuff-box.sh (spliced in at build time, like freebuff-share.sh):
# sends a desktop notification when a Freebuff model finishes its turn.
#
# A Freebuff session is billed by the hour once it starts, so time spent
# waiting after the model already answered is time lost. Freebuff writes one
# JSON line per event to
#   ~/.config/manicode/projects/<project>/chats/<chat>/log.jsonl
# and the line whose top-level `msg` is `Main prompt finished` closes a turn.
# Every line also carries the hostname: freebuff-box.sh gives each sandbox its
# own (--hostname freebuff-$$), so a line from another pane or an older chat
# never matches.
#
# The watcher runs on the host as a child of the wrapper, not inside the
# sandbox: the sandbox has no session bus and notify-send needs one. It only
# reads the chat logs in the shared manicode directory, takes each log's size
# when the sandbox starts so earlier turns (a resumed chat's history too) never
# notify, and exits when bwrap does.

# freebuff_turn_finished <line> <hostname>
#   True when the log line is this sandbox's finished-turn record.
freebuff_turn_finished() {
	local line=$1 hostname=$2
	local host_field="\"hostname\":\"${hostname}\""
	local msg_field='"msg":"Main prompt finished"'
	[[ $line == *"$host_field"* && $line == *"$msg_field"* ]]
}

# freebuff_notify_watch <root_pid> <state_dir> <project> <hostname>
#   Follows the chat logs of <project> under <state_dir>/projects and sends
#   one notification for each new finished-turn line of this sandbox. Runs
#   until <root_pid> (the wrapper, after exec: bwrap) is gone.
#
#   Offsets are byte positions after the last complete line read. A line that
#   is still being written stays past the offset and is read on the next pass.
#   FREEBUFF_NOTIFY_INTERVAL overrides the 1 s poll for the tests.
freebuff_notify_watch() {
	local root_pid=$1 state_dir=$2 project=$3 hostname=$4
	local chats_dir="${state_dir}/projects/${project}/chats"
	local interval="${FREEBUFF_NOTIFY_INTERVAL:-1}"
	local LC_ALL=C
	declare -A offsets=()
	local started file size line offset
	started=$(date +%s)
	while IFS= read -r -d '' file && IFS= read -r -d '' size; do
		offsets["$file"]=$size
	done < <(find "$chats_dir" -name log.jsonl -printf '%p\0%s\0' 2>/dev/null)
	while kill -0 "$root_pid" 2>/dev/null; do
		while IFS= read -r -d '' file; do
			[ -f "$file" ] || continue
			offset=${offsets["$file"]:-0}
			size=$(stat -c %s -- "$file" 2>/dev/null) || continue
			if [ "$size" -lt "$offset" ]; then
				offset=0
			fi
			if [ "$size" -gt "$offset" ]; then
				while IFS= read -r line; do
					offset=$((offset + ${#line} + 1))
					if freebuff_turn_finished "$line" "$hostname"; then
						notify-send -a Freebuff "Freebuff" "Model finished generating" >/dev/null 2>&1 || true
					fi
				done < <(tail -c +$((offset + 1)) -- "$file" 2>/dev/null)
			fi
			offsets["$file"]=$offset
		done < <(find "$chats_dir" -name log.jsonl -newermt "@$((started - 1))" -print0 2>/dev/null)
		sleep "$interval"
	done
}
