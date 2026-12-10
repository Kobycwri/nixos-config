# The stylix settings themselves: one base16 palette (Rose Pine), cursors and
# fonts. This is a plain module without any NixOS-only options, so both the
# system (through themes.nix) and the standalone home profile in flake.nix
# import it: stylix defines the same options in its NixOS and home modules, so
# importing one file keeps the two from drifting apart.
{pkgs, ...}: {
  stylix = {
    enable = true;
    autoEnable = true;
    # stylix compares itself against the home-manager it sees; the flake pins
    # home-manager independently of stylix's own pin, so the check fires on
    # every evaluation even though the two are compatible.
    enableReleaseChecks = false;
    polarity = "dark";
    base16Scheme = "${pkgs.base16-schemes}/share/themes/rose-pine.yaml";

    cursor = {
      package = pkgs.catppuccin-cursors.mochaMauve;
      name = "catppuccin-mocha-mauve-cursors";
      size = 24;
    };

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
}
