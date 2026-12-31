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
    # Wallpaper for wbg and hyprlock (the old shell's default image).
    image = ./wallpaper.png;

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

    # Quickshell was the only Qt app. Keep Stylix's Qt target off so qt5ct,
    # qt6ct and Kvantum stay out of the profile; turn it back on here and in
    # the home block if a Qt app needs the theme.
    targets.qt.enable = false;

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
    stylix.targets = {
      # wbg draws the wallpaper; stop the stylix Hyprland target auto-enabling
      # hyprpaper and the hyprpaper target itself.
      hyprland.hyprpaper.enable = false;
      hyprpaper.enable = false;

      # Stylix's river target still defines the pre-rename
      # wayland.windowManager.river.settings option, which current home-manager
      # only provides as a renamed alias; river is not used here.
      river.enable = false;

      # Keep stylix from stretching MangoHud's font; the gaming base uses real
      # pixel sizes.
      mangohud.fonts.enable = false;

      # The Waybar CSS lives in shell.nix; disabling the target stops stylix
      # from replacing it.
      waybar.enable = false;
      # Match the top-level Qt target: no Qt apps remain.
      qt.enable = false;
    };

    # Stable home paths for apps that save a font file path; each link follows
    # its font package on a switch instead of saving a /nix/store path.
    home.file = {
      ".local/share/fonts/JetBrainsMono".source = "${config.stylix.fonts.monospace.package}/share/fonts/truetype/NerdFonts/JetBrainsMono";
      ".local/share/fonts/NotoSans.ttf".source = "${config.stylix.fonts.sansSerif.package}/share/fonts/noto/NotoSans.ttf";
      ".local/share/fonts/NotoSerif.ttf".source = "${config.stylix.fonts.serif.package}/share/fonts/noto/NotoSerif.ttf";
      ".local/share/fonts/NotoColorEmoji.ttf".source = "${config.stylix.fonts.emoji.package}/share/fonts/noto/NotoColorEmoji.ttf";
    };
  };
}
