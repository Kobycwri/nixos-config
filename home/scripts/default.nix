# Shell scripts for the user. Every *.sh file in this directory is linked to
# ~/.scripts/<name>. Add the file and `git add` it: a flake only sees tracked
# files, so an untracked script silently disappears from the profile even though
# `scripts/check.sh` intent-adds it for its own run. Home-manager then puts it
# on the store and symlinks it; no manual copying. Non-.sh files and
# subdirectories are left alone, so notes or helper directories can live next to
# the scripts.
#
# `*-common.sh` files are sourced, not run, but they still have to be linked:
# each script computes `script_dir` from `dirname "$0"`, which is ~/.scripts
# (the symlink's location, not the store path), and sources the helper from
# there. Leaving them out makes every screenshot/F9 keybind fail silently.
#
# Hyprland calls these by absolute path ($HOME/.scripts/*.sh, see
# home/programs/extra/hyprland.lua), so keep the file names as they are used
# there. Scripts must have the executable bit set (`chmod +x script.sh`) -- the
# store copy keeps the mode of the source file, and scripts/check.sh verifies it.
{lib, ...}: let
  scripts = lib.filterAttrs (
    name: type: type == "regular" && lib.hasSuffix ".sh" name
  ) (builtins.readDir ./.);
in {
  home.file =
    lib.mapAttrs' (name: _: lib.nameValuePair ".scripts/${name}" {source = ./. + "/${name}";})
    scripts;
}
