{ pkgs, ... }:

{
  home.packages = with pkgs; [
    gimp
    krita
    satty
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
