# Stylix: Rose Pine palette (vendored), icons, cursors and fonts.
# Background: docs/desktop.md
{
  config,
  pkgs,
  ...
}: {
  stylix = {
    enable = true;
    # Flake pins home-manager independently of stylix's own pin.
    enableReleaseChecks = false;
    polarity = "dark";
    # Vendored palette: a path literal avoids import-from-derivation on CI.
    base16Scheme = ./rose-pine.yaml;

    cursor = {
      package = pkgs.catppuccin-cursors.mochaMauve;
      name = "catppuccin-mocha-mauve-cursors";
      size = 24;
    };

    icons = {
      enable = true;
      package = pkgs.rose-pine-icon-theme;
      dark = "rose-pine";
      light = "rose-pine-dawn";
    };

    # Explicit so Qt theming does not depend on stylix auto-enable.
    targets.qt.enable = true;

    fonts = {
      monospace = {
        package = pkgs.nerd-fonts.jetbrains-mono;
        name = "JetBrainsMono Nerd Font Mono";
      };
      sansSerif = {
        package = pkgs.noto-fonts;
        name = "Noto Sans";
      };
      serif = {
        package = pkgs.noto-fonts;
        name = "Noto Serif";
      };
      emoji = {
        package = pkgs.noto-fonts-color-emoji;
        name = "Noto Color Emoji";
      };

      sizes = {
        terminal = 11;
        applications = 10;
        popups = 11;
        desktop = 10;
      };
    };
  };

  home-manager.users.${config.primaryUser} = _: {
    # Stylix's river target still defines the pre-rename
    # wayland.windowManager.river.settings option, which current home-manager
    # only provides as a renamed alias; river is not used here.
    stylix.targets.river.enable = false;

    # Keep stylix from stretching MangoHud's font; the gaming base uses real
    # pixel sizes.
    stylix.targets.mangohud.fonts.enable = false;
  };
}
