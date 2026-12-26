# NixOS Project Instructions

## Environment Notes
- Flake target: `.#nixos` (`nixosConfigurations.nixos`). `hosts/nixos/default.nix`
  is the host recipe; `hosts/nixos/user.nix` sets `primaryUser` (here `main`),
  and feature modules attach user settings through
  `home-manager.users.<primaryUser>`.
- Your tool commands execute in `bash` (do not use `nushell` syntax unless
  explicitly invoking `nu -c`).

## Skills
Procedures live in `.agents/skills/` and load on demand; read the one that fits
before improvising.
- `nixos-worktree` — before editing files: make your own worktree and remove it
  after the merge.
- `nixos-option-lookup` — before adding or changing any option, package or binary.
- `nixos-verify` — the check loop, the tool paths, one-off eval and pty recipes.
- `nixos-switch` — applying the config, and what only a live session shows.
- `nixos-audit` — reviewing notes, verifying claims and writing an audit.
- `nixos-music` — MPD/beets/scrobbling, and the sandbox share recipe.
- `ponytail` — run at **lite**: build what was asked, name the smaller option in
  one line instead of building it. It never licenses skipping validation,
  error handling, security or a check the change needs. It is vendored upstream
  and hash-pinned in `skills-lock.json` — override its level here, do not edit
  the skill.

## Guidelines
1. **Verify options and packages first.** Confirm every option name against this
   flake or you are guessing; `nixos-option` reads `/etc/nixos` and is useless
   here. Recipes: `nixos-option-lookup`.
2. **Formatting.** `alejandra <file>` after editing any `.nix` file. New
   scripts: `chmod +x` them, and use `#!/usr/bin/env bash` (or `#!/bin/sh`) —
   `check.sh` rejects any other shebang.
3. **Linting.** The tools live in the devShell (`nix develop --command statix
   check <path>`); `alejandra` and `nom` are also on the system PATH. The same
   linters run as flake checks, so they cannot drift. `git config
   core.hooksPath .githooks` enables the staged-files pre-commit hook (see
   `nixos-verify`).
4. **Verification.** `./scripts/check.sh --strict` before finishing a task.
   Warnings are real here (see `nixos-verify` for why);
   `./scripts/nix-eval.sh` for a one-off value.
5. **Definition of done.** `check.sh --strict` passes, and every item
   `./scripts/post-switch.sh` would report is either passing or named in the
   final message as unverified. That script is host-only and exits 2 where it
   cannot see the host (inside the sandbox), which is a skip, not a pass. Never
   describe switch-time behaviour as tested when no switch ran, and never call
   a check passing because it was not run.
6. **Live Hyprland config.** `./scripts/check-session.sh` reloads the running
   compositor. It is deliberately not part of `check.sh`, which must never
   reload the user's session.
7. **Secrets.** There is no secret in this repository. The GitHub token `nix`
   uses lives outside the store in `/etc/nix/access-tokens.conf` (root-only),
   which `nix.conf` includes; `modules/core/default.nix` is the only pointer to
   it. Never copy a token into the repo or print one, and do not add it to a
   note in `.agents/reviews/` either.
8. **Long analyses.** Write numbered reviews, plans and item lists to
   `.agents/reviews/<date>-<topic>.md` in the main checkout before sending them,
   and re-read that file when the user answers point by point. The directory is
   gitignored and does not exist in a new worktree, so write there even when your
   edits are in `.worktrees/<name>`; notes quoting paths or command output stay
   local. Add a distinguishing word to the name when another agent may be writing
   a note at the same time (see below).
9. **Binary lookup.** `nix-locate --minimal bin/<name>` for "which package owns
   this", and build from this flake rather than the registry when the version
   matters; both are in `nixos-option-lookup`.
10. **Do not commit, push or switch unless asked.** "Apply it" or "does it work"
    is a request for evidence, not permission to change the running system.
11. **Security & scope.** Read, search and edit files inside this repository.
    The verification recipes may read the specific host state they name
    (`/etc/shells`, `journalctl`, `/proc/asound`, and the managed paths under
    `~/.config` that `post-switch.sh` or a skill inspects); never browse `~` as
    a tree, and never read `~/.ssh`, `~/.gnupg` or the contents of a token or
    credential file.
12. **Docs follow the code.** When a change alters behaviour, paths or a check,
    update `README.md`, `docs/` and the skill that describes it in the same
    change: the module table, the tool lists and the check flags are read as
    fact.
13. **Allocators and linkers.** The session uses tuned glibc malloc
    (`GLIBC_TUNABLES`, with `hugetlb=1` for THP in madvise mode), and the Nix
    binary already links mimalloc. Do not add global allocator preloads,
    permanent `LD_PRELOAD` wrappers for desktop apps, or a global stdenv/linker
    override: changing stdenv changes every derivation hash and forces cached
    packages to rebuild from source. For a package this repo compiles locally,
    opt it in with `overrideAttrs` (`NIX_CFLAGS_LINK = "-fuse-ld=mold"`,
    `pkgs.mold` in `nativeBuildInputs`, and
    `GLIBC_TUNABLES = "glibc.malloc.tcache_max=32768"` in the build `env`), as
    the local packages do. Keep `tcache_max` out of the session: desktop apps
    live long and would retain the larger caches. Do not preload mimalloc into
    build derivations: Nix already links it, and it crashes CUDA's `cicc`. For one long allocation-heavy compile, test or data
    command run outside Nix builds, a one-off preload is fine when it helps:
    build the library with
    `nix build --no-link --print-out-paths .#nixosConfigurations.nixos.pkgs.jemalloc`
    and run `LD_PRELOAD=<out>/lib/libjemalloc.so <command>`. Mimalloc is the
    lighter option (`pkgs.mimalloc`, `libmimalloc.so`). Never preload into
    privileged or setuid commands.
14. **Comments.** In `.nix` files, keep only short "why" comments (1–3 lines)
    next to the code. Long background, history, incident notes and upstream
    links go in `docs/<topic>.md`, with `# Background: docs/<topic>.md` at the
    top of the file. Do not add comments that only restate the code. Existing
    script comments stay until a script is next touched.
15. **No AI attribution.** Do not add "Generated with Codebuff" or any other AI
    credit to replies, commit messages or files. No `Co-Authored-By: Codebuff`
    trailer in commits.
16. **Explain changes.** Before you change files, tell the user in one or two
    sentences what you will change and why. In the final message for each
    change, give a short plain-English note: what it does, why, what it costs
    or what could go wrong (trade-offs), how to check it, and how to undo it.
    For a large change, also write a short note in `docs/` that explains the
    reason. Explain Nix terms when you use them.
17. **One change per commit.** Each commit holds one logical change. When the
    user asks for a commit, stage explicit paths only.
18. **Recipe layout.** `hosts/nixos/default.nix` lists the selected features.
    Shared features live in `modules/<area>/<feature>.nix` (or a small folder)
    with system settings and, when needed, a
    `home-manager.users.${config.primaryUser}` block; never write a user name
    in a shared module. Host-only hardware, scripts and personal user settings
    belong in `hosts/nixos/` (`user.nix` for the user).

## Several agents, separate worktrees
More than one agent works in this repository, sometimes at the same time. Make
your changes in your own git worktree, on a branch cut from `main`:

    ./scripts/agent-worktree.sh new <name>
    cd .worktrees/<name>

Start `freebuff` in the main checkout and `cd` into the worktree: the sandbox
binds only its starting directory, and a linked worktree needs the main `.git`
directory to run git. The worktree starts at `main` HEAD, so uncommitted changes
in the main checkout (another agent's work) are not in it; if the task depends
on them, say so rather than copying them in. The `nixos-worktree` skill has the
full procedure.

- **Keep your edits in your worktree.** Do not edit the main checkout or another
  agent's worktree. `check.sh` runs there unchanged; its lock is in that
  worktree's git directory, so checks in separate worktrees run in parallel.
- **Review notes stay in the main checkout.** `.agents/reviews/` is gitignored
  and does not exist in a new worktree; write notes to the main checkout's
  directory (see rule 8).
- **Assume the file moved.** Re-read a file (or `git diff -- <path>`) right
  before editing it. An exact-match edit that fails is a concurrent write, not a
  tool fault: re-read and apply the change to the current text instead of
  forcing it through.
- **Touch only your files.** Stage explicit paths, and never `git commit -a`,
  `git add .`, `git stash`, `git checkout -- <path>` or `git reset --hard`: each
  of those acts on someone else's half-finished edit. Committing stays a user
  request (rule 10); before it, read `git status --short` and
  `git diff --cached` and keep work you did not write out of the commit.
- **Someone else's red check is not yours to fix.** When `check.sh` fails in a
  file you did not touch, name it in the final message (path and first error) and
  stop there. Do not revert, reformat or "repair" it to get a green run.
- **The checks serialise and notice.** `check.sh` and `nix-eval.sh` hold an
  exclusive lock at `.git/agent-worktree.lock` for their whole run and print a
  waiting line when another run has it; do not delete the lock or kill the
  holder (`cat` the file for its pid). In a linked worktree the lock is
  `.git/worktrees/<name>/agent-worktree.lock` and covers only that worktree.
  `check.sh` also warns when the tree changed underneath it: that result
  describes the older state, so rerun before quoting it.
- **Live state is shared.** `check-session.sh`, `systemctl --user …` and a switch
  change the session another agent may be testing in, whichever worktree they
  run from. They stay a user request (rule 10) and never count as proof of your
  own change.
- **Notes are shared too.** `.agents/reviews/` is gitignored and named by date
  and topic alone, so add a distinguishing word (`<date>-<topic>-<agent>.md`) to
  keep two notes from overwriting each other.
- **Finish in the worktree.** Report the worktree path and branch
  (`agent/<name>`) in the final message. Leave changes uncommitted unless the
  user asks for a commit (rule 10). Remove the worktree with
  `./scripts/agent-worktree.sh remove <name>` only when it is clean and its
  branch is merged into `main`; `--force` discards uncommitted work and the
  branch, so use it only when the user asks.
- **When the main checkout is the tree.** If the user asks for a change directly
  in the main checkout, the rules above about re-reading, staging explicit paths
  and not fixing someone else's red check still apply there.
