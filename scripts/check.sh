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
# makes it visible without staging any content, and the entries are removed
# again on exit so a check run leaves the index exactly as it found it.
intent_added=()
drop_intent_to_add() {
  if [ "${#intent_added[@]}" -gt 0 ]; then
    git update-index --force-remove -- "${intent_added[@]}"
  fi
}
trap drop_intent_to_add EXIT

while IFS= read -r -d '' f; do
  git add -N -- "$f"
  intent_added+=("$f")
done < <(git ls-files --others --exclude-standard -z -- '*.nix' '*.sh')

echo "== scripts =="
# home-manager links the store copy verbatim, so a missing executable bit makes
# a keybind fail silently, and a syntax error only shows up when it is pressed.
# Parse each script with the shell its shebang names.
for f in home/scripts/*.sh; do
  if [ ! -x "$f" ]; then
    echo "$f is not executable (chmod +x it)" >&2
    exit 1
  fi

  case "$(head -n 1 "$f")" in
    '#!/bin/sh') sh -n "$f" ;;
    '#!/usr/bin/env bash' | '#!/bin/bash') bash -n "$f" ;;
    *)
      echo "$f: unrecognised shebang: $(head -n 1 "$f")" >&2
      exit 1
      ;;
  esac
done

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
# nom draws progress with cursor escapes, which turn into noise the moment the
# output is captured (agents, CI, `| tee`) and make the log hard to grep. Give
# it a terminal, and fall back to plain output otherwise.
if [ -t 2 ]; then
  nixos-rebuild dry-build --flake ".#nixos" --log-format internal-json -v |& nom --json
else
  nixos-rebuild dry-build --flake ".#nixos"
fi

echo "== all checks passed =="
