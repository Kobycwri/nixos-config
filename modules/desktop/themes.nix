# NixOS-only theming: the palette, icons, cursors and fonts are in
# ./stylix.nix; here are extra font packages, the TTY console font and the
# Xcursor fallback theme. Background: docs/desktop.md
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

  # Stable home path for the same reason as the stylix font links.
  home-manager.users.${config.primaryUser} = _: {
    home.file.".local/share/fonts/NotoCJK".source = "${pkgs.noto-fonts-cjk-sans}/share/fonts/opentype/noto-cjk";
  };
}
