#!/usr/bin/env bash
# Per-agent git worktrees: one branch per change, no shared dirty tree.
#
#   ./scripts/agent-worktree.sh new <name>             .worktrees/<name>, branch agent/<name>
#   ./scripts/agent-worktree.sh remove <name>          only when clean and merged
#   ./scripts/agent-worktree.sh remove <name> --force  discard changes and branch
#   ./scripts/agent-worktree.sh list                   agent worktrees and their state
#
# Run from anywhere inside the repository. Worktrees always live in the main
# checkout's .worktrees/ (gitignored), even when this runs from inside a linked
# worktree. Start freebuff in the main checkout and `cd` into the worktree:
# freebuff-box binds only its start directory, and a linked worktree needs the
# main .git directory to run git.
set -euo pipefail

usage() {
	echo "usage: $0 new <name> | remove <name> [--force] | list" >&2
	exit 2
}

git_common=$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null) || {
	echo "agent-worktree: not inside a git repository" >&2
	exit 2
}
main_root=$(dirname -- "$git_common")
worktrees_dir="$main_root/.worktrees"

valid_name() {
	[[ $1 =~ ^[A-Za-z0-9][A-Za-z0-9._-]*$ ]]
}

worktree_path() {
	printf '%s/%s\n' "$worktrees_dir" "$1"
}

branch_name() {
	printf 'agent/%s\n' "$1"
}

cmd_new() {
	[ "$#" -eq 1 ] || usage
	local name=$1 branch path
	valid_name "$name" || {
		echo "agent-worktree: invalid name '$name'; use letters, digits, '.', '_' or '-' (start with a letter or digit)" >&2
		exit 2
	}
	path=$(worktree_path "$name")
	branch=$(branch_name "$name")
	if [ -e "$path" ]; then
		echo "agent-worktree: $path already exists" >&2
		exit 1
	fi
	if git -C "$main_root" show-ref --verify --quiet "refs/heads/$branch"; then
		echo "agent-worktree: branch $branch already exists; remove its worktree or pick another name" >&2
		exit 1
	fi
	if ! git -C "$main_root" rev-parse --verify --quiet refs/heads/main >/dev/null; then
		echo "agent-worktree: no main branch in $main_root" >&2
		exit 1
	fi
	mkdir -p "$worktrees_dir"
	git -C "$main_root" worktree add --quiet -b "$branch" "$path" main
	printf 'worktree: %s\nbranch:   %s (from main)\n' "$path" "$branch"
}

cmd_remove() {
	[ "$#" -ge 1 ] || usage
	local name=$1 force=0 branch path
	shift
	case ${1:-} in
	"") ;;
	--force) force=1 ;;
	*) usage ;;
	esac
	[ "$#" -le 1 ] || usage
	valid_name "$name" || {
		echo "agent-worktree: invalid name '$name'" >&2
		exit 2
	}
	path=$(worktree_path "$name")
	branch=$(branch_name "$name")
	if ! git -C "$main_root" worktree list --porcelain | grep -qxF -- "worktree $path"; then
		echo "agent-worktree: no worktree named $name ($path)" >&2
		exit 1
	fi
	if [ "$force" -eq 0 ]; then
		if [ -n "$(git -C "$path" status --porcelain 2>/dev/null || true)" ]; then
			echo "agent-worktree: $name has uncommitted changes; commit them, or pass --force to discard them" >&2
			exit 1
		fi
		if git -C "$main_root" show-ref --verify --quiet "refs/heads/$branch" &&
			! git -C "$main_root" merge-base --is-ancestor "refs/heads/$branch" refs/heads/main; then
			echo "agent-worktree: branch $branch is not merged into main; merge it, or pass --force to discard it" >&2
			exit 1
		fi
	fi
	if [ "$force" -eq 1 ]; then
		git -C "$main_root" worktree remove --force -- "$path"
	else
		git -C "$main_root" worktree remove -- "$path"
	fi
	if git -C "$main_root" show-ref --verify --quiet "refs/heads/$branch"; then
		if [ "$force" -eq 1 ]; then
			git -C "$main_root" branch -D -- "$branch" >/dev/null
		else
			git -C "$main_root" branch -d -- "$branch" >/dev/null
		fi
	fi
	printf 'removed worktree %s and branch %s\n' "$name" "$branch"
}

cmd_list() {
	[ "$#" -eq 0 ] || usage
	local line wt="" branch="" state shown=0
	while IFS= read -r line || [ -n "$line" ]; do
		case $line in
		worktree\ *) wt=${line#worktree } ;;
		branch\ *) branch=${line#branch } ;;
		esac
		if [ -z "$line" ]; then
			if [ -n "$wt" ]; then
				case $wt in
				"$worktrees_dir"/*)
					shown=1
					branch=${branch#refs/heads/}
					state=clean
					if [ -n "$(git -C "$wt" status --porcelain 2>/dev/null || true)" ]; then
						state=modified
					fi
					printf '%-24s %-32s %s\n' "${wt##*/}" "${branch:-detached}" "$state"
					;;
				esac
			fi
			wt="" branch=""
		fi
	done < <(
		git -C "$main_root" worktree list --porcelain
		printf '\n'
	)
	if [ "$shown" -eq 0 ]; then
		echo "no agent worktrees in $worktrees_dir"
	fi
}

cmd=${1:-}
if [ "$#" -gt 0 ]; then
	shift
fi
case $cmd in
new) cmd_new "$@" ;;
remove) cmd_remove "$@" ;;
list) cmd_list "$@" ;;
*) usage ;;
esac
