# Shell scripts for the user. Every *.sh file in this directory is linked to
# ~/.scripts/<name>, so moving a script here is all that is needed: home-manager
# puts it on the store and symlinks it, no manual chmod or copying. Non-.sh
# files and subdirectories are left alone, so notes or helper directories can
# live next to the scripts.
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
