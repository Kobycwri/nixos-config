#!/usr/bin/env bash
# Sourced by check.sh and nix-eval.sh. Nix ignores untracked files, so every
# file it reads by path has to be marked intent-to-add before an evaluation in a
# dirty tree: a new module does not exist to the evaluator, and an untracked
# script silently disappears from the profile because the feature modules read
#   their scripts/ directories by path. `.c` is here because
# modules/agents/seccomp-filter.c and modules/desktop/side-peek.c are derivation
# sources, `.lua`/`.yaml`/`.png` because the Hyprland config, the stylix palette
# and the stylix wallpaper are read the same way, and `.patch` because feature
# modules read their patches by path.
#
# More than one agent can work in this tree at a time (AGENTS.md), so the two
# operations that touch the index are written not to disturb the other one:
#
#   take_worktree_lock   holds an exclusive flock in .git/ for the whole run.
#                        The mark is repo-wide state, so two runs adding and
#                        removing entries at once can drop each other's entries
#                        halfway through an evaluation.
#   unmark_intent_files  removes only the marks this run created, and only while
#                        the entry is still the empty intent-to-add blob. A
#                        concurrent `git add` of real content for the same path,
#                        or a mark someone left by hand, survives.
#
# The caller calls the lock and both helpers, and registers unmark_intent_files
# on EXIT. Keeping the suffix list here means a path-read suffix cannot be added
# in one script and forgotten in the other.

# Set by take_worktree_lock. The descriptor stays open for the life of the
# process, which is what holds the lock: nothing has to release it.
agent_lock_fd=

# Owned here rather than by the caller, so `set -u` holds in cleanup even when
# nothing was marked.
intent_added=()

mark_untracked_files() {
	while IFS= read -r -d '' f; do
		# A file that is already in the index -- including one someone left
		# intent-to-add by hand -- must not be recorded here: the cleanup removes
		# what this loop added, and dropping an entry it did not create would
		# lose index state the user put there.
		if git ls-files --cached --error-unmatch -- "$f" >/dev/null 2>&1; then
			continue
		fi
		git add -N -- "$f"
		intent_added+=("$f")
	done < <(git ls-files --others --exclude-standard -z -- '*.nix' '*.sh' '*.lua' '*.yaml' '*.c' '*.patch' '*.png')
}

unmark_intent_files() {
	local f blob empty
	[ "${#intent_added[@]}" -gt 0 ] || return 0
	empty=$(printf '' | git hash-object --stdin)
	for f in "${intent_added[@]}"; do
		# Stage 0 only: a conflicted path has three entries and is not ours to
		# touch. An entry that has gone means someone else removed it already.
		blob=$(git ls-files --stage -- "$f" | awk '$3 == 0 { print $2; exit }')
		# Gone from the index already (removed by another agent): nothing to
		# unmark and nothing to report.
		[ -n "$blob" ] || continue
		if [ "$blob" != "$empty" ]; then
			echo "leaving $f staged: its index entry is not the intent-to-add mark this run made" >&2
			continue
		fi
		git update-index --force-remove -- "$f"
	done
	intent_added=()
}

take_worktree_lock() {
	local git_dir lock wait="${AGENT_LOCK_WAIT:-900}"
	# flock is util-linux, which the deliberately minimal `nix develop .#ci`
	# shell does not promise. A CI job has its own checkout and nothing to
	# serialise against, so run unlocked there instead of failing the build.
	if ! command -v flock >/dev/null 2>&1; then
		echo "flock not on PATH, running without the worktree lock" >&2
		return 0
	fi
	git_dir=$(git rev-parse --git-dir)
	lock="$git_dir/agent-worktree.lock"
	exec {agent_lock_fd}>>"$lock"
	if ! flock -n "$agent_lock_fd"; then
		printf 'another run holds %s; waiting up to %ss for it\n' "$lock" "$wait" >&2
		if ! flock -w "$wait" "$agent_lock_fd"; then
			printf 'still locked after %ss, not racing it over the index\n' "$wait" >&2
			return 1
		fi
	fi
	# Readable while held, so a run that is waiting can say who has it.
	printf '%s %s\n' "$$" "$(date --iso-8601=seconds)" >"$lock"
}
