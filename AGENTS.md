# NixOS Project Instructions

## Environment Notes
- Flake target: `.#nixos` (`nixosConfigurations.nixos`).
- Your tool commands execute in `bash` (do not use `nushell` syntax unless explicitly invoking `nu -c`).

## Guidelines
1. **Verify Options & Packages First:**
   - Use the `nixos` MCP tools (when loaded) to search Nixpkgs packages, NixOS options, and Home Manager options.
   - Verify exact option paths directly against this flake with:
     `nix eval --raw .#nixosConfigurations.nixos.options.<option.path>.description`
   - Home Manager options are not reachable under `config.home-manager.users…`.
     Evaluate the standalone profile instead (about 2 s):
     `nix eval --raw '.#homeConfigurations."main@nixos".options.<option.path>.description'`
     The `nixos` MCP does not index every Home Manager option, so when it returns
     nothing, read the module itself:
     `nix eval --raw --impure --expr '(builtins.getFlake "path:'"$PWD"'").inputs.home-manager.outPath'`
     and grep `modules/programs/<name>.nix` in that store path.
   - Never use `nixos-option` (it inspects `/etc/nixos` rather than this flake).

2. **Formatting:**
   - After modifying any `.nix` file, run `alejandra <file>` (or `alejandra .`) to format it.

3. **Linting:**
   - `flake.nix`'s devShell is the only list of lint and diagnostic tools
     (`alejandra`, `shellcheck`, `shfmt`, `statix`, `deadnix`, `jq`, `nom`,
     `nvd`, `nix-index`, `desktop-file-utils`, `lua5_4`), so it cannot drift from
     what the checks run. `alejandra` and `nom` are also installed system-wide
     by `modules/agents/default.nix`, so those two run directly. Check rather
     than assume: `command -v statix` is empty — `statix`, `deadnix`, `jq`,
     `shfmt`, `shellcheck`, `nix-index` and `nushell` are devShell-only. The
     shell still gives file:line output:
     `nix develop --command shellcheck -x scripts/check.sh`
     (likewise `statix check <path>`, `deadnix --fail <path>`, `shfmt -d`, `jq`,
     `nvd diff`). `lua5_4` is there as an interpreter to try snippets in, not as
     a check: the `lua` check uses Hyprland's own parser.
   - The same linters run as checks:
     `nix build .#checks.<system>.{lint,shellcheck,shellformat,lua}`.

4. **Build Verification:**
   - Before finishing a task, run `./scripts/check.sh` (or `nix run .#check`).
     It marks untracked `.nix`/`.sh` files intent-to-add first, because `nix eval`
     ignores untracked files and a new module otherwise does not exist to Nix.
     It then parses every script, runs `alejandra --check`, `nix flake check
     --no-build`, the fast flake checks (lint, shellcheck, shellformat, lua) and
     the dry-build below (`--fast` stops after evaluation) and summarizes
     evaluation warnings.
   - The dry-build goes through `nom` only when stderr is a terminal; captured
     output is plain so it stays greppable. Do not add `|& nom --json` to your
     own piped reruns.
   - Warnings are not cosmetic here. Removing a "redundant"
     `networking.useNetworkd` once put networkd and dhcpcd on the same interface
     and silently dropped the generated `99-*.network` units, and a single buried
     warning line was the only trace. `./scripts/check.sh --strict` fails on them;
     without it they are summarized and the run continues. Read that summary.
   - For a one-off value, use `./scripts/nix-eval.sh [nix eval args...]` rather
     than bare `nix eval`: Nix cannot see untracked files, and `check.sh` removes
     its own intent-to-add marks on exit, so a module written but not yet added
     is invisible to the evaluator. The wrapper marks and restores the index.
   - Interactive programs (a nushell REPL, foot, fuzzel) need a pty:
     `./scripts/pty-run.sh [--plain] <cmd...>`; `--plain` strips escape codes so
     the output is readable in a log. Give the program a throwaway config home
     (`XDG_CONFIG_HOME=$(mktemp -d)`) because a first launch writes files there.
   - After a switch, `./scripts/post-switch.sh` reports the login shell against
     `/etc/shells`, failed units, `noctalia.service` and `hyprctl configerrors`.
     `./scripts/check-lock-inputs.sh` reports which inputs keep their own
     `nixpkgs` and which follow the root pin (advisory, never fails).
   - `.githooks/pre-commit` runs alejandra, statix, deadnix (and shfmt,
     shellcheck on staged scripts) in about a second; enable it per clone with
     `git config core.hooksPath .githooks`.

5. **Live Hyprland config:**
   - The `lua` check loads every file with `Hyprland --verify-config`, which
     catches syntax errors, unknown config keys and bad `hl.*` arguments without
     a compositor. Applying the config needs a session: `./scripts/check-session.sh`
     reloads and prints `hyprctl configerrors`, and fails when
     `HYPRLAND_INSTANCE_SIGNATURE` is not inherited. It is deliberately not part
     of `check.sh`, which must not reload the live compositor.

6. **Secrets:**
   - `sops` is installed by `modules/core/secrets.nix`; `sops secrets/secrets.yaml`
     edits the encrypted file and needs the age key at
     `~/.config/sops/age/keys.txt`. Secrets are rendered at boot into
     `/run/secrets/` (files) and `/run/secrets-rendered/` (templates); a rendered
     token proves decryption works, not that the CLI is present.

7. **Long analyses:**
   - Write numbered reviews, plans and item lists to
     `.agents/reviews/<date>-<topic>.md` before sending them, and re-read that
     file when the user answers point by point. The directory is gitignored, so
     notes quoting paths or command output stay local.

8. **Binary / Package Lookup:**
   - If you need to find which package provides a binary, use `nix-locate --minimal bin/<name>` (the index comes prebuilt from `modules/agents/default.nix`) or search via the `nixos` MCP.
   - To run a binary at the version this system actually ships, build it from
     the flake, not from the registry: `nix build --no-link --print-out-paths
     .#nixosConfigurations.nixos.pkgs.<package>`. `nixpkgs#<package>` resolves
     through the flake registry's own pin, which can differ from this flake's.

9. **Security & Scope:**
   - Only read, search, and edit files inside this repository.
   - Never inspect or read files outside this directory (such as `~`, `~/.ssh`, or `~/.gnupg`).
