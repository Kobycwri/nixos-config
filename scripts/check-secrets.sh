#!/usr/bin/env bash
# Compare the sops secret names this configuration declares with the keys that
# actually exist in the encrypted file.
#
#   ./scripts/check-secrets.sh [secrets-file]
#
# sops resolves a secret by name at boot: a name declared in the config but
# missing from the file renders an empty or absent entry (the nix token include
# would then be an empty file), and a renamed key silently orphans the old one.
# Neither shows up in `check.sh`, because evaluation only sees the name.
#
# Only names cross the pipe into jq: the decrypted JSON is never printed, and
# this script must never be changed to print it. An unused key is reported but
# is not a failure -- it may be kept for a machine that is not this one.
#
# jq is a devShell-only tool, so the script re-executes itself once inside the
# flake's devShell instead of failing on a bare system PATH.
set -euo pipefail

root=$(git rev-parse --show-toplevel)
cd "$root"
file=${1:-secrets/secrets.yaml}

if ! command -v jq >/dev/null 2>&1; then
	if [ -n "${CHECK_SECRETS_IN_SHELL:-}" ]; then
		echo "jq is still missing inside the devShell" >&2
		exit 1
	fi
	CHECK_SECRETS_IN_SHELL=1 exec nix develop "$root" --command "$0" "$@"
fi

if [ ! -f "$file" ]; then
	echo "no such secrets file: $file" >&2
	exit 1
fi

declared=$(
	./scripts/nix-eval.sh --json \
		.#nixosConfigurations.nixos.config.sops.secrets \
		--apply builtins.attrNames |
		jq -r '.[]' | sort -u
)
present=$(sops decrypt --output-type json "$file" | jq -r 'keys[]' | sort -u)

failed=0
missing=$(comm -23 <(printf '%s\n' "$declared") <(printf '%s\n' "$present") | grep . || true)
if [ -n "$missing" ]; then
	failed=1
	echo "declared but not in $file:" >&2
	printf '%s\n' "$missing" | sed 's/^/  /' >&2
fi

unused=$(comm -13 <(printf '%s\n' "$declared") <(printf '%s\n' "$present") | grep . || true)
if [ -n "$unused" ]; then
	echo "in $file but declared nowhere (kept, not a failure):"
	printf '%s\n' "$unused" | sed 's/^/  /'
fi

if [ "$failed" -ne 0 ]; then
	echo "add the missing keys with: sops $file" >&2
	exit 1
fi

echo "every declared secret exists in $file"
