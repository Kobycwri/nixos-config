#!/usr/bin/env bash
# Size a package's closure, or the union of several, before removing it.
#
#   ./scripts/measure.sh '.#nixosConfigurations.nixos.pkgs.prismlauncher'
#   ./scripts/measure.sh '.#nixosConfigurations.nixos.pkgs.wineWow64Packages.full' \
#     '.#nixosConfigurations.nixos.pkgs.winetricks'
#
# More than one argument reports only the union: packages that share a graphics
# stack cost far less together than the sum of their own closures, and the union
# is the space that would actually be released.
set -euo pipefail

if [ "$#" -eq 0 ]; then
	echo "usage: $0 <installable>..." >&2
	exit 2
fi

work_dir=$(mktemp -d)
trap 'rm -rf "$work_dir"' EXIT

for target in "$@"; do
	# path-info only reads the store, so the closure has to exist first: a package
	# already installed does, one that is only being weighed usually does not.
	nix build --no-link "$target" >/dev/null
	nix path-info -r "$target" >>"$work_dir/paths"
done
sort -u -o "$work_dir/paths" "$work_dir/paths"

# One byte count per path, so the sum is the space freed if every one of them
# became unreferenced. Some of it is usually shared with the rest of the
# system, so treat this as an upper bound.
xargs -a "$work_dir/paths" nix-store -q --size |
	awk '{sum += $1} END {printf "%.1f MiB in %.2f GiB\n", sum / 1048576, sum / 1073741824}'
printf '%s path(s), union of %s installable(s)\n' "$(wc -l <"$work_dir/paths")" "$#"
