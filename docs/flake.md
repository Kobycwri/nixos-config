# Flake notes

Background moved out of `flake.nix`. The flake has one host
(`nixosConfigurations.nixos`), repo checks and devShells. There is no standalone
`homeConfigurations` output: home-manager is applied by the system;
`hosts/nixos/user.nix` sets `primaryUser` and feature modules attach user
settings through `home-manager.users.<primaryUser>`
(`hosts/nixos/home-manager.nix` turns it on).

## Inputs and pins

All inputs are pinned in `flake.lock`. Only two keep their own `nixpkgs`, and
only where the pin pays for itself:

- `chaotic`: its cache (`nyx-cache.chaotic.cx`) is built against chaotic's own
  nixpkgs. Following the root pin would turn the CachyOS kernel and Proton into
  local compiles.
- `yapfast`: no cache and a large Rust tree (LLVM, x264), so its pin keeps a
  nixpkgs-only bump from rebuilding it. It temporarily tracks PR #696 (picker
  scrolling performance); switch back to `github:yapfast/yapfast` once merged.

Everything else follows the root `nixpkgs`:

- `home-manager`, `stylix`, `llm-agents`, `nix-index-database`.
- `quadra` compiles locally either way; a separate pin would only add a source
  tree and let a named update move its nixpkgs along.
- `nightcap` ships a release AppImage, so nothing compiles.
- `nightcap-android` is a small source build that is cheap to rebuild, and its
  own pin added no paths the system did not already have.
- `sls-steam` is a small local build that hooks Steam and follows the root pin.
- `roblox-launcher` is the local GTK project in `~/Projects/roblox-launcher`,
  consumed as a local git input
  (`git+file:///home/main/Projects/roblox-launcher?ref=main`) so its source,
  flake and docs stay out of this repo. Only committed files on `main` enter
  the system; commit in the project, then update the lock with
  `nix flake update roblox-launcher`. It follows the root `nixpkgs`.

ASSella is not an input: it has no upstream flake or nixpkgs package.
`modules/gaming/steam.nix` fetches and wraps its pinned release AppImage
directly; update it by changing the version and hash there. Fleasion is handled
the same way in `modules/gaming/fleasion.nix`: its pinned Linux release binary,
with the host libraries added to `programs.nix-ld.libraries` instead of a
wrapper. Kari uses a pinned Linux release binary in `modules/apps/kari.nix`.

Update selectively: `nix flake update nixpkgs` bumps the root package set and
everything that follows it. `chaotic`, `yapfast` and `roblox-launcher` only move
when named, and ASSella and Kari move only when their pinned URLs change. A bare
`nix flake update` updates everything at once, which defeats the pins.

## Outputs

- `system = import ./hosts/nixos/platform.nix` is the one platform definition.
  `hosts/nixos/default.nix` sets `nixpkgs.hostPlatform` from the same file, so
  the two cannot disagree and `nixosSystem` needs no `system` argument.
- `nixos` imports `hosts/nixos`, `home-manager.nixosModules.home-manager`,
  `stylix.nixosModules.stylix` and `chaotic.nixosModules.default`.
- Tooling outputs use `nixpkgs.legacyPackages.${system}` instead of `nixos.pkgs`:
  an error in a module then cannot break `nix fmt` or `nix develop`.
- `formatter` is `alejandra`, the same tool as `nix fmt`.
- `apps.check` runs `scripts/check.sh` against the working tree. It must be run
  from inside the repo, because `check.sh` finds the tree with
  `git rev-parse --show-toplevel`.

## Local builds: mold and tcache

`localBuild pkgs drv` opts a package this repo compiles into mold and a 32 KiB
glibc tcache during the build, without changing nixpkgs' stdenv (which would
invalidate every cached package and force rebuilds from source):

- `NIX_CFLAGS_LINK = "-fuse-ld=mold"` plus `pkgs.mold` in `nativeBuildInputs`.
- `GLIBC_TUNABLES = "glibc.malloc.tcache_max=32768"` in the build `env`.

The Nix daemon does not inherit session variables. `tcache_max` stays out of
the session: desktop apps live long and would retain the larger caches.
Mimalloc is not preloaded into build derivations because it crashes CUDA's
`cicc` (Nix already links mimalloc itself).

Packages that opt in: `llama-cpp-cuda`, `blissify`, the patched
`listenbrainz-mpd`, `mako` (the timeout bar and hover-pause patch from
`modules/desktop`),
`quadra`, `nightcap-android`, `sls-steam`, `steamnetsock-patch` and `yapfast`.

`sls-steam` only gets the build-time tcache setting: its Makefile hardcodes
`g++` and its linker flags, so the mold flag is unused. It also carries a local
patch that makes its logger skip desktop notifications.

For one long allocation-heavy command outside a Nix build, a one-off preload is
fine when it helps: build jemalloc with
`nix build --no-link --print-out-paths .#nixosConfigurations.nixos.pkgs.jemalloc`
and run `LD_PRELOAD=<out>/lib/libjemalloc.so <command>`. Mimalloc is the lighter
option. Never preload into privileged or setuid commands.

## Checks

`checks.${system}` (built by `nix flake check` or `check.sh`):

- `toplevel`: the full system (`nix flake check` builds it; use `--no-build` to
  stop after evaluation).
- `formatting`: `alejandra --check` on the tree.
- `shellformat`: `shfmt --diff` on every `.sh` and `.githooks/pre-commit`. The
  fix is `nix develop --command shfmt -w .`; shfmt is not on the system PATH.
- `lint`: `deadnix --fail` (unused bindings) and `statix check` (anti-patterns).
- `shellcheck`: `shellcheck -x` on every `.sh` and `.githooks/pre-commit`.
- `workflows`: `actionlint` on `.github/workflows/*.yml`.
- `lua`: runs `Hyprland --verify-config` on every `.lua` under `modules/`
  (today `modules/desktop/hyprland.lua`). Hyprland reads the file as an
  opaque string, so a misspelled `hl.*` call would otherwise surface only at
  login. It uses `nixos.config.programs.hyprland.package`, so overriding the
  package changes what is verified. It needs Hyprland on PATH (a 1.2 GiB
  closure), which is why `--ci` skips it.

The standalone `home` check is gone with `homeConfigurations`.

## DevShells

- `default`: `actionlint`, `alejandra`, `deadnix`, `desktop-file-utils`, `jq`,
  `nix-index`, `nom`, `nvd`, `shellcheck`, `shfmt`, `statix`.
- `ci`: `alejandra`, `bash`, `git` only — the tools `scripts/check.sh` runs
  itself. `nix-index` is not in cache.nixos.org (it builds against the chaotic
  cache), so carrying it into CI compiled it on every cold runner. The lint,
  shellcheck, shfmt and actionlint checks run from `checks` through Nix, so
  their tools arrive from cache.nixos.org.
- `nix develop .#ci` is what GitHub Actions uses:
  `nix develop .#ci --command ./scripts/check.sh --ci --strict`.
