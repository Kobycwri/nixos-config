# Home-manager entry point for the `main` user.
#
# Imported from the flake (homeConfigurations."main@nixos") and from
# hosts/nixos/home-manager.nix, so the same modules describe the profile both
# when the system activates it and when it is built standalone.
{lib, ...}: {
  imports = [
    ./common.nix
    ./scripts/default.nix
    ./programs/default.nix
    ./programs/nushell.nix
    ./programs/hyprland.nix
    ./programs/noctalia.nix
    ./programs/coding.nix
    ./programs/llm.nix
    ./programs/browsers.nix
    ./programs/steam.nix
    ./programs/music.nix
  ];

  # Supplied by the NixOS user definition when activated through the system;
  # only the standalone output needs these to be spelled out.
  home.username = lib.mkDefault "main";
  home.homeDirectory = lib.mkDefault "/home/main";
}
