---
name: nixos-worktree
description: >
  Create and use a per-agent git worktree for your changes, so parallel agents
  never edit one shared tree. Use before changing any file in this repository,
  and when you need to list, finish or remove a worktree.
---

# Working in your own worktree

Every change goes in its own worktree under `.worktrees/<name>`, on branch
`agent/<name>` made from `main`. The main checkout stays for reviewing and
merging; another agent's uncommitted work is never in your tree.

## Start

Run from the main repository root, not from inside `.worktrees/`:
`freebuff-box` binds only its start directory, and a linked worktree needs the
main `.git` directory to run git.

```bash
./scripts/agent-worktree.sh new fix-audio
cd .worktrees/fix-audio
```

`new` prints the path and branch and refuses an existing name or branch. The
worktree starts at the `main` commit, not at uncommitted changes in the main
checkout. If the task depends on another agent's in-progress edit, say so, or
work in the main tree only when the user asks you to.

## Inside the worktree

- Edit only files inside the worktree. Do not touch the main checkout or another
  worktree.
- `./scripts/check.sh --strict` runs here unchanged. Its lock is
  `.git/worktrees/<name>/agent-worktree.lock`, so checks in separate worktrees
  run in parallel; only two runs in the same worktree wait for each other.
- Untracked files and intent-to-add marks belong to this worktree's index only.
- Review notes are shared and stay in the main checkout. Find it with
  `main_root=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")`
  and write to `"$main_root"/.agents/reviews/`. Do not create a second reviews
  directory inside the worktree.
- Do not commit unless the user asks (AGENTS.md rule 10). If asked, stage
  explicit paths; the branch is `agent/<name>`.

## Finish

Report the worktree path and branch in the final message. The user merges
`agent/<name>` into `main` after committing if they asked for that. Once the
worktree is clean and its branch is merged, remove it from the main checkout:

```bash
./scripts/agent-worktree.sh remove fix-audio         # refuses dirty or unmerged
./scripts/agent-worktree.sh remove fix-audio --force # discards both; ask first
```

`./scripts/agent-worktree.sh list` shows each agent worktree, its branch and
whether it is clean or modified.
