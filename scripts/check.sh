#!/usr/bin/env bash
# Repository checks: format, evaluate, lint, dry-build.
#
# Run from anywhere inside the repo (`./scripts/check.sh`, `nix run .#check`).
#
#   --fast    stop before the dry-build (after the fast checks)
#   --strict  fail when evaluation emits a warning (see below)
#   --ci      what GitHub Actions runs: implies --fast and builds only the
#             cheap checks, leaving the two that need a real machine to the
#             local run (see below)
set -euo pipefail

root=$(git rev-parse --show-toplevel)
cd "$root"

fast=0
strict=0
ci=0
for arg in "$@"; do
	case $arg in
	--fast) fast=1 ;;
	--strict) strict=1 ;;
	--ci)
		ci=1
		fast=1
		;;
	*)
		echo "usage: $0 [--fast] [--strict] [--ci]" >&2
		exit 2
		;;
	esac
done

work_dir=$(mktemp -d)

# Nix ignores untracked files in a dirty tree, so a newly written module does
# not exist as far as `nix eval` is concerned until it is added. Intent-to-add
# makes it visible without staging any content, and the entries are removed
# again on exit so a check run leaves the index exactly as it found it. `.c` is
# included because modules/agents/seccomp-filter.c is read by path, as a
# derivation source, which fails the same way as an untracked .nix file.
intent_added=()
drop_intent_to_add() {
	if [ "${#intent_added[@]}" -gt 0 ]; then
		git update-index --force-remove -- "${intent_added[@]}"
	fi
	rm -rf "$work_dir"
}
trap drop_intent_to_add EXIT

while IFS= read -r -d '' f; do
	# A file that is already in the index -- including one someone left
	# intent-to-add by hand -- must not be recorded here: the trap removes what
	# this loop added, and dropping an entry it did not create would lose index
	# state the user put there.
	if git ls-files --cached --error-unmatch -- "$f" >/dev/null 2>&1; then
		continue
	fi
	git add -N -- "$f"
	intent_added+=("$f")
done < <(git ls-files --others --exclude-standard -z -- '*.nix' '*.sh' '*.lua' '*.yaml' '*.c')

echo "== scripts =="
# home-manager links the store copy verbatim, so a missing executable bit makes
# a keybind fail silently, and a syntax error only shows up when it is pressed.
# Parse each script with the shell its shebang names. The pre-commit hook has no
# .sh extension (git requires that name) and is covered here instead.
for f in scripts/*.sh home/scripts/*.sh .githooks/pre-commit; do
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

# Hyprland calls the scripts by absolute path and the `lua` check only proves the
# keybind compiles, so a renamed script would leave a keybind that silently does
# nothing. Every $HOME/.scripts/*.sh path in the Lua has to name a real file.
# Failing on an empty list keeps the regex from quietly checking nothing.
echo "== keybind scripts =="
# The $HOME in the pattern is a literal part of the Lua path, not an expansion.
# shellcheck disable=SC2016
mapfile -t keybind_scripts < <(grep -oE '\$HOME/\.scripts/[A-Za-z0-9._-]+\.sh' home/programs/extra/hyprland.lua | sed 's|.*/||' | sort -u)
if [ "${#keybind_scripts[@]}" -eq 0 ]; then
	echo "no \$HOME/.scripts/*.sh references found in hyprland.lua (regex out of date?)" >&2
	exit 1
fi
for name in "${keybind_scripts[@]}"; do
	if [ ! -f "home/scripts/$name" ]; then
		echo "hyprland.lua references \$HOME/.scripts/$name, but home/scripts/$name does not exist" >&2
		exit 1
	fi
done

echo "== formatting =="
alejandra --check .

echo "== evaluation =="
# --no-build only evaluates the checks, so they are built for real below.
nix flake check --no-build

# Warnings here are not cosmetic. Dropping a "redundant" networking.useNetworkd
# once left networkd and dhcpcd fighting over the same interface and silently
# removed the generated 99-*.network units; the only trace was one warning line
# buried in this script's output. Evaluate the same derivations the build does
# and collect stderr, which apart from Nix's dirty-tree notice holds only
# warnings, so a multi-line warning arrives intact instead of being cut to its
# first line.
echo "== evaluation warnings =="
warnlog="$work_dir/warnings"
: >"$warnlog"
nix eval --raw .#nixosConfigurations.nixos.config.system.build.toplevel.drvPath >/dev/null 2>>"$warnlog"
nix eval --raw '.#homeConfigurations."main@nixos".activationPackage.drvPath' >/dev/null 2>>"$warnlog"
# Two spellings to catch: the module system reports an option problem as
# "evaluation warning:", while anything a module passes to lib.warn or
# lib.trivial.warn arrives as a bare "trace: warning:". Missing the second kind
# once let a real stylix version warning print on every evaluation while
# --strict still passed.
grep -v '^warning: Git tree ' "$warnlog" >"$work_dir/warnings.txt" || true
warnings=$(grep -cE 'evaluation warning:|^trace: warning:' "$work_dir/warnings.txt" || true)

if [ "$warnings" -eq 0 ]; then
	echo "none"
else
	echo "$warnings warning(s):"
	cat "$work_dir/warnings.txt"
	if [ "$strict" -eq 1 ]; then
		echo "--strict given, failing" >&2
		exit 1
	fi
	echo "rerun with --strict to fail on these"
fi

# The fast checks. `toplevel` is left out because the dry-build builds it
# anyway, `formatting` already ran above, and `shellformat`'s shfmt is not on
# the system PATH (it lives in the devShell), so it runs here where Nix provides
# it. The platform comes from the host, not from this script, and is printed so
# a renamed `checks.<system>` attribute is obvious rather than just "does not
# exist".
#
# Two checks are too expensive for the CI runner and stay local:
#
#   home  builds the whole standalone profile, so on an empty store it compiles
#         every package in it, yapfast's Rust tree included.
#   lua   needs Hyprland on PATH, which is a 1.2 GiB closure to download even
#         though cache.nixos.org serves it.
#
# --ci leaves both out. `nix flake check --no-build` above still evaluates them,
# which is the part that catches an option the standalone path lacks; what CI no
# longer sees is a derivation that fails to build or a Lua runtime error.
system=$(nix eval --raw .#nixosConfigurations.nixos.config.nixpkgs.hostPlatform.system)
echo "== checks ($system) =="
if [ "$ci" -eq 1 ]; then
	echo "home profile and lua: left to the local run (--ci)"
	nix build --no-link .#checks."$system".{lint,shellcheck,shellformat,workflows}
else
	nix build --no-link .#checks."$system".{lint,shellcheck,shellformat,lua,workflows,home}
fi

if [ "$fast" -eq 1 ]; then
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
