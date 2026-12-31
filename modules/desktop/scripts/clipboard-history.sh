#!/usr/bin/env bash
# Clipboard history picker (SUPER+SHIFT+V): show cliphist entries in fuzzel
# (preview column only) and put the chosen entry back on the clipboard, keeping
# the image MIME type for image entries.
set -euo pipefail

lines=$(cliphist list 2>/dev/null || true)
[[ -n $lines ]] || exit 0
mapfile -t entries <<<"$lines"
index=$(
	printf '%s\n' "${entries[@]}" |
		fuzzel --dmenu --with-nth=2 --no-sort --index --counter --prompt "Clipboard " --placeholder "Search clipboard"
) || exit 0
[[ $index =~ ^[0-9]+$ ]] || exit 0
((index < ${#entries[@]})) || exit 0
entry=${entries[index]}
id=${entry%%$'\t'*}
if [[ $entry =~ \[\[[[:space:]]binary[[:space:]]data[[:space:]].*[[:space:]](png|jpe?g|gif|webp|bmp)[[:space:]] ]]; then
	case ${BASH_REMATCH[1]} in
	png) mime=image/png ;;
	jpg | jpeg) mime=image/jpeg ;;
	gif) mime=image/gif ;;
	webp) mime=image/webp ;;
	bmp) mime=image/bmp ;;
	esac
	cliphist decode "$id" | wl-copy --type "$mime"
else
	cliphist decode "$id" | wl-copy
fi
