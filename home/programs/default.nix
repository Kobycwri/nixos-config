{ pkgs, ... }:

{
  home.packages = with pkgs; [
    gimp
    krita
    satty
    theclicker
    librewolf
    wl-clipboard
    playerctl
    grim
    grimblast
    slurp
    wayfreeze
    wiremix
    wl-gammarelay-rs
    rayburst
  ];

  programs.foot.enable = true;
  programs.fuzzel.enable = true;
  programs.btop = {
    enable = true;
    package = null;
  };

  gtk.iconTheme = {
    name = "Papirus-Dark";
    package = pkgs.papirus-icon-theme;
  };
}
