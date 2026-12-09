# NixOS Project Instructions

## Environment Notes
- Flake target: `.#nixos` (`nixosConfigurations.nixos`).
- Your tool commands execute in `bash` (do not use `nushell` syntax unless explicitly invoking `nu -c`).

## Guidelines
1. **Verify Options & Packages First:**
   - Use the `nixos` MCP tools (when loaded) to search Nixpkgs packages, NixOS options, and Home Manager options.
   - Verify exact option paths directly against this flake with:
     `nix eval --raw .#nixosConfigurations.nixos.options.<option.path>.description`
   - Never use `nixos-option` (it inspects `/etc/nixos` rather than this flake).

2. **Formatting:**
   - After modifying any `.nix` file, run `alejandra <file>` (or `alejandra .`) to format it.

3. **Linting:**
   - `flake.nix`'s devShell is the only list of lint and diagnostic tools
     (`alejandra`, `shellcheck`, `statix`, `deadnix`, `jq`, `nom`, `nvd`,
     `nix-index`, `desktop-file-utils`), so it cannot drift from what the checks
     run. `alejandra` and `nom` are also installed system-wide by
     `modules/agents/default.nix`, so those two run directly; the rest are only
     in the shell, which still gives file:line output:
     `nix develop --command shellcheck -x scripts/check.sh`
     (likewise `statix check <path>`, `deadnix --fail <path>`, `jq`, `nvd diff`).
   - The same linters run as checks: `nix build .#checks.<system>.{lint,shellcheck,lua}`.

4. **Build Verification:**
   - Before finishing a task, run `./scripts/check.sh` (or `nix run .#check`).
     It marks untracked `.nix`/`.sh` files intent-to-add first, because `nix eval`
     ignores untracked files and a new module otherwise does not exist to Nix.
     It then runs the formatting check, `nix flake check --no-build`, and the
     dry-build below (`--fast` stops after evaluation).
   - The dry-build goes through `nom` only when stderr is a terminal; captured
     output is plain so it stays greppable. Do not add `|& nom --json` to your
     own piped reruns.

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
   - If you need to find which package provides a binary, use `nix-locate --minimal bin/<name>` (note: requires the `nix-index` database to be populated) or search via the `nixos` MCP.

9. **Security & Scope:**
   - Only read, search, and edit files inside this repository.
   - Never inspect or read files outside this directory (such as `~`, `~/.ssh`, or `~/.gnupg`).
