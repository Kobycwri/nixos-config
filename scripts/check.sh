#!/usr/bin/env bash
# Repository checks: format, evaluate, lint, dry-build.
#
# Run from anywhere inside the repo (`./scripts/check.sh`, `nix run .#check`) or
# pass --fast to skip the system dry-build.
set -euo pipefail

root=$(git rev-parse --show-toplevel)
cd "$root"

# Nix ignores untracked files in a dirty tree, so a newly written module does
# not exist as far as `nix eval` is concerned until it is added. Intent-to-add
# makes it visible without staging any content.
git ls-files --others --exclude-standard -z -- '*.nix' '*.sh' |
  xargs -0 --no-run-if-empty git add -N --

echo "== formatting =="
alejandra --check .

echo "== evaluation =="
# --no-build only evaluates the checks, so they are built for real below.
nix flake check --no-build

# The fast checks. `toplevel` is left out because the dry-build builds it
# anyway, and `formatting` already ran above. The platform comes from the host,
# not from this script, and is printed so a renamed `checks.<system>` attribute
# is obvious rather than just "does not exist".
system=$(nix eval --raw .#nixosConfigurations.nixos.config.nixpkgs.hostPlatform.system)
echo "== checks ($system) =="
nix build --no-link .#checks."$system".{lint,shellcheck,lua}

if [ "${1:-}" = "--fast" ]; then
  echo "== dry-build skipped (--fast) =="
  exit 0
fi

echo "== dry-build =="
nixos-rebuild dry-build --flake ".#nixos" --log-format internal-json -v |& nom --json

echo "== all checks passed =="
