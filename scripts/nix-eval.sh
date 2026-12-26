#!/usr/bin/env bash
# `nix eval` wrapper for a dirty tree.
#
# Nix ignores untracked files, so a module written but not yet `git add`-ed does
# not exist to the evaluator: every expression that reaches it fails with
#
#   error: Path 'modules/apps/x.nix' in the repository "..." is not tracked by Git.
#
# scripts/check.sh works around this for its own run, but it drops the
# intent-to-add entries again on exit, so "check.sh passed, now eval the value
# it declared" fails for a new file. This does the same marking around a single
# nix invocation and restores the index afterwards.
#
#   ./scripts/nix-eval.sh --raw .#nixosConfigurations.nixos.config.boot.loader.timeout
#   ./scripts/nix-eval.sh --json '.#nixosConfigurations.nixos.config.home-manager.users.main.home.stateVersion'
set -euo pipefail

root=$(git rev-parse --show-toplevel)
cd "$root"

intent_added=()
cleanup() {
	unmark_intent_files
}
trap cleanup EXIT

# .lua, .yaml, .sh and .c files are included because
# modules/desktop/hyprland.lua, modules/desktop/rose-pine.yaml,
# scripts under modules/*/scripts and hosts/*/scripts, and
# modules/agents/seccomp-filter.c are read by path, which fails the same way as a
# .nix file. mark_untracked (scripts/untracked.sh, shared with check.sh) carries
# the suffix list in one place.
# shellcheck source=scripts/untracked.sh
source "$root/scripts/untracked.sh"
# Same lock as check.sh: the mark is repo-wide index state, and a second run
# removing entries mid-evaluation would break this one.
take_worktree_lock || exit 1
mark_untracked_files

# Not exec: the trap has to run so the index is left as it was found.
nix eval "$@"
