{ pkgs, ... }:

{
  imports = [
    ./audio.nix
    ./themes.nix
  ];

  programs.sway = {
    enable = true;
    extraOptions = [
      "--unsupported-gpu"
    ];
  };

  xdg.portal.enable = true;
  xdg.portal.extraPortals = with pkgs; [
    xdg-desktop-portal-wlr
    xdg-desktop-portal-gtk
  ];
}
