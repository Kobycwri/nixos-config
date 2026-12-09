#!/usr/bin/env bash
# Report how each direct flake input gets its `nixpkgs`, and flag pins that no
# longer buy anything.
#
# Only two inputs here are supposed to keep their own nixpkgs (chaotic needs its
# own because its binary cache is built against it; yapfast has no cache and
# would rebuild a large Rust tree on a nixpkgs-only bump). Everything else is
# meant to `follows` the root pin. Finding a redundant one used to mean reading
# flake.lock by hand and comparing node revisions, which is what turned up
# `nightcap-android`.
#
# Read-only and advisory: a pin on the root's revision is reported as removable,
# but a matching revision alone does not prove the pin is pointless, so nothing
# fails. flake.lock is JSON; the query is a Nix expression rather than jq so the
# script works outside the devShell.
#
#   ./scripts/check-lock-inputs.sh
set -euo pipefail

root=$(git rev-parse --show-toplevel)
cd "$root"

expr=$(
	cat <<'NIX'
let
  lock = builtins.fromJSON (builtins.readFile ./flake.lock);
  nodes = lock.nodes;
  rootInputs = nodes.root.inputs;
  rootRev = nodes.${rootInputs.nixpkgs}.locked.rev or "";
  short = r: builtins.substring 0 7 r;
  # The root's own nixpkgs entry is not an input that could follow itself.
  names = builtins.filter (i: i != "nixpkgs") (builtins.attrNames rootInputs);
  subOf = i: nodes.${rootInputs.${i}}.inputs.nixpkgs or null;
  pins = builtins.filter (i: builtins.isString (subOf i)) names;
  followers = builtins.filter (i: let s = subOf i; in s != null && !builtins.isString s) names;
  none = builtins.filter (i: subOf i == null) names;
  line = i:
    let
      sub = subOf i;
      node = nodes.${sub};
      rev = node.locked.rev or "";
    in
    "  ${i} -> ${sub} (${short rev})"
    + (
      if rev == rootRev
      then "  same revision as root: follows would drop this pin (keep only if it buys a cache or avoids a rebuild)"
      else ""
    );
in
"root nixpkgs: ${short rootRev}\n\n"
+ "keep their own nixpkgs (${toString (builtins.length pins)}):\n"
+ builtins.concatStringsSep "\n" (map line pins)
+ "\n\nfollow the root nixpkgs (${toString (builtins.length followers)}):\n  "
+ builtins.concatStringsSep " " followers
+ "\n"
+ (
  if none == []
  then ""
  else "without a nixpkgs input (${toString (builtins.length none)}):\n  "
  + builtins.concatStringsSep " " none + "\n"
)
NIX
)

nix eval --raw --impure --expr "$expr"
echo
echo "See the README's Inputs section for which pins are intentional."
