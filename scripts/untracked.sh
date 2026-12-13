#!/usr/bin/env bash
# Sourced by check.sh and nix-eval.sh. Nix ignores untracked files, so every
# file it reads by path has to be marked intent-to-add before an evaluation in a
# dirty tree: a new module does not exist to the evaluator, and an untracked
# script silently disappears from the profile because home/scripts/default.nix
# lists that directory with builtins.readDir. `.c` is here because
# modules/agents/seccomp-filter.c is a derivation source, and `.lua`/`.yaml`
# because the Hyprland config and the stylix palette are read the same way.
#
# The caller owns `intent_added` and the EXIT trap that removes these entries,
# so the index is left exactly as it was found. Keeping the suffix list here
# means a new path-read suffix cannot be added in one script and forgotten in
# the other.
mark_untracked_files() {
	while IFS= read -r -d '' f; do
		# A file that is already in the index -- including one someone left
		# intent-to-add by hand -- must not be recorded here: the trap removes
		# what this loop added, and dropping an entry it did not create would
		# lose index state the user put there.
		if git ls-files --cached --error-unmatch -- "$f" >/dev/null 2>&1; then
			continue
		fi
		git add -N -- "$f"
		intent_added+=("$f")
	done < <(git ls-files --others --exclude-standard -z -- '*.nix' '*.sh' '*.lua' '*.yaml' '*.c')
}
