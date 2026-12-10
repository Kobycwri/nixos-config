#!/usr/bin/env bash
# `nix eval` wrapper for a dirty tree.
#
# Nix ignores untracked files, so a module written but not yet `git add`-ed does
# not exist to the evaluator: every expression that reaches it fails with
#
#   error: Path 'home/programs/x.nix' in the repository "..." is not tracked by Git.
#
# scripts/check.sh works around this for its own run, but it drops the
# intent-to-add entries again on exit, so "check.sh passed, now eval the value
# it declared" fails for a new file. This does the same marking around a single
# nix invocation and restores the index afterwards.
#
#   ./scripts/nix-eval.sh --raw .#nixosConfigurations.nixos.config.boot.loader.timeout
#   ./scripts/nix-eval.sh --json .#homeConfigurations.\"main@nixos\".config.home.stateVersion
set -euo pipefail

root=$(git rev-parse --show-toplevel)
cd "$root"

intent_added=()
drop_intent_to_add() {
	if [ "${#intent_added[@]}" -gt 0 ]; then
		git update-index --force-remove -- "${intent_added[@]}"
	fi
}
trap drop_intent_to_add EXIT

# .lua, .yaml, .sh and .c files are included because
# home/programs/extra/hyprland.lua, modules/desktop/rose-pine.yaml,
# home/scripts/*.sh and modules/agents/seccomp-filter.c are read by path, which
# fails the same way as a .nix file. A script is the quiet case:
# home/scripts/default.nix lists that directory with builtins.readDir, which
# only sees tracked files, so an untracked script would be missing from the
# profile instead of erroring. scripts/check.sh keeps the same suffix list.
while IFS= read -r -d '' f; do
	if git ls-files --cached --error-unmatch -- "$f" >/dev/null 2>&1; then
		continue
	fi
	git add -N -- "$f"
	intent_added+=("$f")
done < <(git ls-files --others --exclude-standard -z -- '*.nix' '*.sh' '*.lua' '*.yaml' '*.c')

# Not exec: the trap has to run so the index is left as it was found.
nix eval "$@"
