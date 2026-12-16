# Theming: the palette, icons, cursors and fonts are in ./stylix.nix, which
# the standalone home profile imports as well. What is left here is NixOS-only:
# extra font packages, the console font (the TTY font, unrelated to the
# Wayland session) and the system Xcursor fallback theme.
{
  config,
  pkgs,
  ...
}: {
  imports = [./stylix.nix];

  # The "default" Xcursor theme inherits the configured cursor theme, so apps
  # that only look up default (Steam/Chromium without Xresources) still find it.
  xdg.icons.fallbackCursorThemes = [config.stylix.cursor.name];

  fonts.packages = with pkgs; [
    noto-fonts-cjk-sans
  ];

  console = {
    font = "Lat2-Terminus16";
    packages = [pkgs.terminus_font];
  };
}
