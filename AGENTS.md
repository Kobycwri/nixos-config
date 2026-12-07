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

3. **Build Verification:**
   - Before finishing a task, test evaluation and building via `nom`:
     `nixos-rebuild dry-build --flake .#nixos --log-format internal-json -v |& nom --json`

4. **Binary / Package Lookup:**
   - If you need to find which package provides a binary, use `nix-locate --minimal bin/<name>` (note: requires the `nix-index` database to be populated) or search via the `nixos` MCP.

5. **Security & Scope:**
   - Only read, search, and edit files inside this repository.
   - Never inspect or read files outside this directory (such as `~`, `~/.ssh`, or `~/.gnupg`).
