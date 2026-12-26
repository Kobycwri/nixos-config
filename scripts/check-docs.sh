#!/usr/bin/env bash
# Advisory docs-drift check: every script and agent skill is named in README.md,
# and every check.sh flag is described in the nixos-verify skill.
#
# Docs drift is the one finding every audit here has had: a renamed script, a
# new flag or a moved skill leaves a stale list behind and only a reader
# notices. The script/skill lists fail the check; the flag comparison is
# advisory while its wording settles, so it prints without failing.
#
#   ./scripts/check-docs.sh
set -euo pipefail

root=$(git rev-parse --show-toplevel)
cd "$root"

failed=0
for script in scripts/*.sh hosts/*/scripts/*.sh modules/*/scripts/*.sh; do
	if ! grep -qF -- "$(basename "$script")" README.md; then
		echo "README.md does not name $script" >&2
		failed=1
	fi
done

for skill in .agents/skills/*/SKILL.md; do
	name=$(basename "$(dirname "$skill")")
	if ! grep -qF -- "$name" README.md; then
		echo "README.md does not name the $name skill" >&2
		failed=1
	fi
done

echo "== check.sh flags vs nixos-verify =="
advisory=0
while IFS= read -r flag; do
	if ! grep -qF -- "$flag" .agents/skills/nixos-verify/SKILL.md; then
		echo "nixos-verify does not mention $flag (advisory)" >&2
		advisory=1
	fi
done < <(sed -n 's/^#   \(--[a-z-]*\).*/\1/p' scripts/check.sh | sort -u)
if [ "$advisory" -eq 0 ]; then
	echo "none"
fi

if [ "$failed" -ne 0 ]; then
	echo "== README is missing a script or skill ==" >&2
	exit 1
fi
echo "== docs lists are complete =="
