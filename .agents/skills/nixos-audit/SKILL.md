---
name: nixos-audit
description: >
  Audit this repository's configuration, scripts and agent notes: read the
  newest review first, verify every claim against the current tree, and write
  one numbered, gitignored note. Use for a review request, a "what is still
  true" pass, or before starting a multi-item plan.
---

# Auditing this repository

Six audit rounds here re-derived the same procedure, and one round repeated a
claim a later round found wrong (`hardware.cpu.amd.updateMicrocode`). This is
the version that avoids both.

## Order of work

1. Read the newest substantive note in the main checkout's `.agents/reviews/`
   first, and check its "fixed" list against the current tree, never against its
   own claims. From a worktree, find that directory with
   `main_root=$(dirname "$(git rev-parse --path-format=absolute --git-common-dir)")`
   and list `"$main_root"/.agents/reviews/*.md`. A worktree has no review notes
   of its own.
2. `git status --short`, `git log --oneline -5` and `git worktree list`: know
   what is already dirty (another agent may be mid-edit), what changed recently
   and which per-agent worktrees are in flight. An audit is read-only, so it
   needs no worktree of its own; if it must change files, create one first
   (`nixos-worktree` skill).
3. Run `./scripts/check.sh --strict`. While a heavy package in the home profile
   is unbuilt (llama.cpp/CUDA, yapfast), `./scripts/check.sh --ci --strict` is
   the iteration gate: it skips `home` and `lua`, which the local default
   builds. Use `--no-home` when you want the `lua` check but not the profile,
   and `--only <stage>` to rerun one stage while narrowing a failure.
4. Verify each claim in the current tree (`rg`, read the file, run the small
   script). A note saying "applied" is not evidence.
5. Write the note, then check the final message against it.

## Mark every claim

- `[verified]` — seen in the current tree or reproduced by a command in this
  session; name the command.
- `[needs host]` — cannot run here (`post-switch.sh`, `check-session.sh`,
  `check-sandbox.sh`, a real switch). Those scripts exit 2 when the machine
  cannot run them; that is a skip, not a pass. Say what would prove it and what
  you did instead.
- `[opinion]` — a judgement about cost, ordering or taste, not a fact.

A green check is not a tested switch. `check.sh` proves evaluation and builds;
it cannot prove a unit started or a keybind fired.

## The tools

- `./scripts/check.sh` — the complete gate; it marks untracked files
  intent-to-add, holds the worktree's `agent-worktree.lock` and prints stage
  timings.
- `./scripts/agent-worktree.sh` — list per-agent worktrees, or create/remove one
  when the task edits files.
- `./scripts/nix-eval.sh --raw .#…` — one-off values in a dirty tree.
- `./scripts/measure.sh '.#…'` — closure size before recommending a removal.
- `./scripts/check-lock-inputs.sh` — which inputs pin their own nixpkgs.
- `./scripts/pty-run.sh --plain` — programs that need a terminal.
- `./scripts/test-scripts.sh` — pure logic and static lists (tag cleaners, PNG
  check, share parser, wrapper unsetenv/seccomp); `check.sh` runs it too.
- `./scripts/check-docs.sh` — README/skill drift; advisory.
- `./scripts/post-switch.sh` / `./scripts/check-sandbox.sh` — host only.

## The note

Write numbered reviews to the main checkout's
`.agents/reviews/<date>-<topic>-<agent>.md` (gitignored), not inside a worktree.
Add the agent word when another one may write at the same time.
Keep the format the existing notes use:

1. scope and the verification run (command, exit status, limits),
2. what is fixed and should not be re-opened,
3. what is still true, verified in the tree,
4. suggestions, smallest first,
5. what is not worth doing.

When the user answers point by point, re-read the note before replying
(AGENTS.md rule 8); do not reconstruct it from memory.

## What not to do

- Do not re-open an item without reading the current code: most old tooling
  findings here are already fixed and re-reporting them wastes the user's time.
- Do not stash, reset or revert another agent's work to get a green run; name
  the failing file and first error instead.
- Do not run `check-session.sh`, `systemctl --user …`, a switch or a sandbox
  launch unless the user asked for live evidence.
