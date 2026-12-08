# nixos-config

Single-host NixOS flake (`nixosConfigurations.nixos`) with home-manager for the
`main` user.

## Layout

```
flake.nix              inputs + outputs (nixosConfigurations, homeConfigurations)
hosts/nixos/           machine-specific: hardware, filesystems, networking, home-manager glue
modules/               shared NixOS modules, grouped by concern
  core/                boot, locale, networking, users, shell, secrets, packages
  hardware/            GPU drivers
  desktop/             audio, theming (stylix), Hyprland
  gaming/              steam, gamescope, tools, uinput rule
  services/            gc, keyrings
  agents/              agent tooling (freebuff, nix-index)
home/
  common.nix           home-manager settings shared by every profile
  nixos.nix            profile entry point (imports programs/*)
  programs/            per-program home-manager config
secrets/               sops-encrypted secrets (see .sops.yaml)
```

Each group's `default.nix` only lists imports and group-wide settings; the
options themselves live in the sibling files.

## Commands

```sh
# Evaluate + build the system without switching
nixos-rebuild dry-build --flake .#nixos

# Same, with nom for readable output
nixos-rebuild dry-build --flake .#nixos --log-format internal-json -v |& nom --json

# Apply
sudo nixos-rebuild switch --flake .#nixos

# Format, or fail if a .nix file is not formatted
nix fmt
nix flake check --no-build

# Everything at once: formatting, evaluation, dry-build (--fast stops after
# evaluation). Marks untracked .nix/.sh files intent-to-add first, since Nix
# ignores them otherwise.
./scripts/check.sh
nix run .#check

# Tools used by the checks (alejandra, deadnix, statix, nom, jq, nix-index,
# desktop-file-utils)
nix develop
```

`nix flake check` also builds the system derivation (`checks.<system>.toplevel`).

`homeConfigurations."main@nixos"` evaluates the same profile standalone; the
system normally applies it through `home-manager.users.main`.

## Editing notes

- Format with `alejandra .`.
- `hosts/nixos/hardware.nix` is hand-maintained. It started life as the
  `nixos-generate-config` output, but the generator is no longer used: edit the
  file directly when disks or kernel modules change. Running
  `nixos-generate-config --show-hardware-config` still prints a fresh version to
  compare against.
- `.agents/mcp.json` deliberately runs `mcp-nixos` from the tip of its git
  repository instead of pinning a revision, so the MCP tools track upstream and
  are often newer than the `nixpkgs` this flake pins. Pin a revision there if
  that ever has to match the system exactly.
- Check options against this flake, never `nixos-option`:
  `nix eval .#nixosConfigurations.nixos.options.<path>.description`
