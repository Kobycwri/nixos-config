#!/usr/bin/env bash
# Repository checks: format, evaluate, dry-build.
#
# Run from anywhere inside the repo (`./scripts/check.sh`, `nix run .#check`) or
# pass --fast to stop after evaluation instead of building the system.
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
nix flake check --no-build

if [ "${1:-}" = "--fast" ]; then
  echo "== dry-build skipped (--fast) =="
  exit 0
fi

echo "== dry-build =="
nixos-rebuild dry-build --flake ".#nixos" --log-format internal-json -v |& nom --json

echo "== all checks passed =="
