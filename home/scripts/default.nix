# Shell scripts for the user. Every file in this directory except this one is
# linked to ~/.scripts/<name>, so moving a script here is all that is needed:
# home-manager puts it on the store and symlinks it, no manual chmod or copying.
#
# Hyprland calls these by absolute path ($HOME/.scripts/*.sh, see
# home/programs/extra/hyprland.lua), so keep the file names as they are used
# there. Scripts must have the executable bit set (`chmod +x script.sh`) --
# the store copy keeps the mode of the source file.
{lib, ...}: let
  scripts = lib.filterAttrs (name: type: type == "regular" && name != "default.nix") (builtins.readDir ./.);
in {
  home.file =
    lib.mapAttrs' (name: _: lib.nameValuePair ".scripts/${name}" {source = ./. + "/${name}";})
    scripts;
}
