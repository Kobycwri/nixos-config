{ pkgs, ... }:

{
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
