---
name: nixos-verify
description: >
  Run this repository's verification loop: format, script parsing, evaluation,
  lint, dry-build and — when a compositor is running — the live Hyprland reload.
  Use before finishing any change to configuration, scripts or flake, and when a
  check fails and you need to know which one and why.
---

# Verifying a change

## The one command

```bash
./scripts/check.sh            # format, scripts, eval, lint, dry-build
./scripts/check.sh --fast     # stop before the dry-build
./scripts/check.sh --strict   # also fail on evaluation warnings
./scripts/check.sh --ci       # --fast, cheap checks only (what CI runs)
./scripts/check.sh --no-home  # local run without the standalone home profile
./scripts/check.sh --only monitor  # one stage, then stop
```

Stages are `scripts` (syntax checks plus `test-scripts.sh`), `keybinds`,
`monitor`, `format`, `eval`, `warnings`, `checks` and `dry-build`; the run ends
with a `== timings ==` list so the repeated evaluations and the two expensive
checks are visible. `--only` is for
narrowing a failure, not for finishing a task: the default run is complete.

CI runs `nix develop .#ci --command ./scripts/check.sh --ci --strict`; that is
the invocation that reproduces a red build locally. While a heavy package in
the home profile is unbuilt (llama.cpp/CUDA, yapfast), use the same
`--ci --strict` as the iteration gate: the default local run builds
`checks.home`, so an unrelated package change can occupy it for a long time.
`--no-home` is the same trade for a local run that still needs the `lua` check.

The runner is weak, so
`--ci` drops the two expensive checks (`home`: every package in the standalone
profile; `lua`: a 1.2 GiB Hyprland closure) and `.#ci` is the light devShell, no
nix-index, which is absent from cache.nixos.org. Both checks still run in a
local `./scripts/check.sh`, so a green CI run never means a copy of the config
that was never built was pushed. `nix run .#check` (flake `apps.check`) runs
the full check without the devShell wrapper, but only from inside the
repository: `check.sh` finds the tree with `git rev-parse --show-toplevel`.

It marks untracked `.nix`/`.sh`/`.lua`/`.yaml`/`.c` files intent-to-add first,
because `nix eval` cannot see untracked files — a new module would otherwise
"not exist" — and it removes the marks it created on exit, so the index is left
as it was found. Content another agent staged for the same path while the run
was going survives that cleanup; an older version removed the entry by path and
threw such a staged change away. The non-Nix suffixes are there because Hyprland's Lua config, stylix's
palette and the seccomp filter's C source are all read by path; `.sh` is there
because `home/scripts/default.nix` lists that directory by path too, so an
untracked script would silently vanish from the evaluated profile instead of
erroring. The script stage also fails when a `$HOME/.scripts/*.sh` path named in
`hyprland.lua` has no matching file in `home/scripts/`: the `lua` check proves
the keybind compiles, not that the file it names exists.

Use `--strict` when you are finishing a task: warnings are not cosmetic here.
Dropping a "redundant" `networking.useNetworkd` once put networkd and dhcpcd on
the same interface and silently removed the generated `99-*.network` units; one
buried warning line was the only trace. Without `--strict` warnings are
summarized and the run continues — read that summary.

The dry-build goes through `nom` only when stderr is a terminal; captured output
is plain so it stays greppable. Do not add `|& nom --json` to a piped rerun.

## The pieces, if you need one alone

- `alejandra --check .` — format. Fix with `alejandra <file>`.
- `nix flake check --no-build` — evaluates every check and both profiles.
- `nix build .#checks.<system>.{lint,shellcheck,shellformat,lua,workflows,home}`
  — the fast checks. `home` is the standalone profile's activation package: it
  builds for real (not just evaluates), because eval alone cannot catch a
  derivation that fails after a double-applied overlay. That is why `--ci` drops
  it and `lua` from this list, and why a local run keeps both. `<system>` comes
  from `nix eval --raw .#nixosConfigurations.nixos.config.nixpkgs.hostPlatform.system`.
- `./scripts/measure.sh <installable>…` — closure size of one package, or the
  union of several. Use the union when weighing a removal: shared paths are
  counted once, and that is the space actually released.
- `./scripts/check-session.sh` — reloads the running compositor and prints
  `hyprctl configerrors`; exits 2 when `HYPRLAND_INSTANCE_SIGNATURE` is not
  inherited (host only). Deliberately not part of `check.sh`, which must not
  reload the live compositor.
- `./scripts/check-lock-inputs.sh` — advisory report of which inputs keep their
  own `nixpkgs`; never fails.
- `./scripts/test-scripts.sh` — plain-bash tests for the logic and static lists
  that have no Nix check: the tag cleaners, `png_complete`, the sandbox share
  parser, the turn-finished notification watcher, the wrapper's unsetenv list,
  the seccomp denies and the per-agent worktree helper. The `scripts` stage of
  `check.sh` runs it; it can also be run alone after touching those.
- `./scripts/agent-worktree.sh new|list|remove <name>` — per-agent git worktrees
  under `.worktrees/`, branch `agent/<name>`; the `nixos-worktree` skill covers
  the workflow.
- `./scripts/check-docs.sh` — fails when README.md no longer names a script or
  skill; the `check.sh` flag comparison is advisory.
- `./scripts/check-sandbox.sh` — host only: a read-only `/` and the installed
  wrapper's refusals. Its parser and static-list half is in `test-scripts.sh`.
  Exits 2 inside `freebuff-box` (bwrap cannot create a namespace there), so
  that is a skip, not a pass.

## Tools live in the devShell

`statix`, `deadnix`, `jq`, `shfmt` and `shellcheck` live only in the devShell;
run them through it. `alejandra`, `nom`, `nix-index`/`nix-locate` and `nu` are
already on PATH (system profile or the user profile), so do not wrap those:

```bash
nix develop --command shellcheck -x scripts/check.sh
nix develop --command statix check <one path>   # statix takes a single TARGET
```

The devShell is the single source for the lint tools the checks use, so they
cannot drift. `nu` is not in it — it comes from `home/programs/nushell.nix`.

## One-off values and interactive programs

```bash
./scripts/nix-eval.sh --raw .#nixosConfigurations.nixos.config.<option>
```

Bare `nix eval` cannot see untracked files, and `check.sh` removes its own
intent-to-add marks on exit, so a module written but not yet added is invisible.
The wrapper marks and restores the index.

An option whose value is an attrset of internal definitions (for example
`systemd.network.units`) fails when `--json` forces it, because each entry's
`name` has no value until the generators run. Read the keys instead; the flags
after the installable are passed straight to `nix eval`:

```bash
./scripts/nix-eval.sh --json '.#nixosConfigurations.nixos.config.systemd.network.units' \
  --apply 'builtins.attrNames'
```

Interactive programs (a nushell REPL, foot, fuzzel) need a pty:
`./scripts/pty-run.sh [--plain] <cmd…>`. `--plain` strips escape codes so the
output is readable in a log. Give the program a throwaway config home
(`XDG_CONFIG_HOME=$(mktemp -d)`) because a first launch writes files there.

## Inside the agent sandbox

`freebuff-box` replaces `/run` with a tmpfs and gives the agent its own `$HOME`,
so a session started there cannot reach the user manager, the compositor or the
real home directory, except the paths named in `FREEBUFF_BOX_SHARE` (one launch
only; see README). `check-session.sh` and `post-switch.sh` exit 2 and
`systemctl --user` fails there for the same reason; `ls ~/.config` says nothing
about what the host actually has. Do not call such a check passing: read the generated
file list out of the home-manager generation if the question is about managed
paths, and report the rest as unverified. Start `freebuff` in the main checkout
before working in a worktree: the sandbox binds only its start directory, and a
linked worktree's `.git` file points into the main `.git` directory, which would
be hidden.

## Several agents and worktrees

Make edits in your own worktree (`.worktrees/<name>`, branch `agent/<name>`);
`check.sh` and `nix-eval.sh` work there unchanged. They hold an exclusive lock in
the worktree's git directory — `.git/agent-worktree.lock` in the main checkout,
`.git/worktrees/<name>/agent-worktree.lock` in a linked worktree — for their
whole run, so runs in separate worktrees do not block each other. A second run
in the same worktree prints `another run holds …; waiting up to 900s for it`
and waits rather than racing the index: that is normal, not a hang, and
`AGENT_LOCK_WAIT` changes the timeout. If it never clears, `cat` the lock file
for the holder's pid; do not delete the lock or kill the run.

When the tree changes underneath a run, `check.sh` ends with `warning: files
changed while this run was going`. The result describes the tree as it was at
the start: rerun (with `--fast` while an edit is still in flight) before treating
it as proof of anything.

A failure in a file you did not touch belongs to whoever is editing it. Name the
path and the first error in the final message and leave the file alone; reverting
or reformatting it makes their work worse and hides the real state of the tree.

## The pre-commit hook

`.githooks/pre-commit` runs alejandra, statix, deadnix and — on staged scripts —
the executable-bit check, shfmt and shellcheck, in about a second. Enable it per
clone with `git config core.hooksPath .githooks`. It is not enabled
automatically.
