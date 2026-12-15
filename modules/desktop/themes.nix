# Theming: the palette, icons, cursors and fonts are in ./stylix.nix, which
# the standalone home profile imports as well. What is left here is NixOS-only:
# extra font packages and the console font (the TTY font, unrelated to the
# Wayland session).
{pkgs, ...}: {
  imports = [./stylix.nix];

  fonts.packages = with pkgs; [
    noto-fonts-cjk-sans
  ];

  console = {
    font = "Lat2-Terminus16";
    packages = [pkgs.terminus_font];
  };
}
