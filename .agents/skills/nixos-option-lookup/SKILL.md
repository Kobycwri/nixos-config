---
name: nixos-option-lookup
description: >
  Find the exact NixOS or Home Manager option, package, or owning binary in this
  flake before touching config. Use when adding or changing an option, checking
  that a package exists, reading an option's default or description, or working
  out which package provides a command. Never guess an option name.
---

# Looking things up in this flake

The flake is the source of truth. The `nixos` MCP tools index nixpkgs in general
and are the fastest first guess, but they can lag this pin (and their Home
Manager index is not this input's), so confirm anything you intend to write.

## NixOS options

```bash
nix eval --raw .#nixosConfigurations.nixos.options.<option.path>.description
nix eval --json .#nixosConfigurations.nixos.options.<option.path>.default
nix eval --json .#nixosConfigurations.nixos.options.<option.path>.type.description
```

- Use `--json` for booleans, lists and attrsets: `--raw` fails on them.
- List a subtree instead of guessing: `nix eval --json .#nixosConfigurations.nixos.options.<prefix> --apply builtins.attrNames`.
- Never use `nixos-option`: it inspects `/etc/nixos`, not this flake.
- In a dirty tree (a module written but not `git add`-ed) use
  `./scripts/nix-eval.sh` in place of `nix eval`; bare eval cannot see the file.

## Home Manager options

Home-manager is applied by the NixOS module: feature modules attach to
`home-manager.users.<primaryUser>` (`hosts/nixos/user.nix` sets
`primaryUser = "main"`), so the option definitions live in the pinned
home-manager input, not in a standalone profile. When the MCP and the eval both
come up empty, read the module itself:

```bash
nix eval --raw --impure --expr '(builtins.getFlake "path:'"$PWD"'").inputs.home-manager.outPath'
# then grep modules/programs/<name>.nix or modules/services/<name>.nix under that store path
```

To read a value this configuration sets, evaluate the home-manager submodule of
the system:

```bash
nix eval --json '.#nixosConfigurations.nixos.config.home-manager.users.main.<path>'  # primaryUser of this host
```

## Packages and the binaries they provide

```bash
nix-locate --minimal bin/<name>          # needs the prebuilt index (modules/agents/nix-index.nix)
nix build --no-link --print-out-paths .#nixosConfigurations.nixos.pkgs.<package>
```

`nix build …pkgs.<package>` matters when behaviour depends on the version: it
builds the one this system actually ships, while `nixpkgs#<package>` resolves
through the flake registry's own pin and can differ.

For a package's file list without building the whole thing, build it and read
`$(nix build --no-link --print-out-paths …)/bin` — or ask `nix-locate` first.
