# The stylix settings themselves: one base16 palette (Rose Pine), matching
# icons and cursors, and fonts. This is a plain module without any NixOS-only
# options, so both the system (through themes.nix) and the standalone home
# profile in flake.nix import it: stylix defines the same options in its NixOS
# and home modules, so importing one file keeps the two from drifting apart.
{pkgs, ...}: let
  # rose-pine-cursor ships the XCursor theme as BreezeX-RosePine-Linux, while
  # rose-pine-hyprcursor ships only the Hyprland format under its own name.
  # Merge them into one theme directory so stylix.cursor can name a single
  # theme for XCURSOR_THEME, GTK/XWayland and HYPRCURSOR_THEME.
  rosePineCursors = pkgs.runCommandLocal "rose-pine-cursors" {} ''
    mkdir -p $out/share/icons/rose-pine-cursors
    cp -r ${pkgs.rose-pine-cursor}/share/icons/BreezeX-RosePine-Linux/. $out/share/icons/rose-pine-cursors/
    cp -r ${pkgs.rose-pine-hyprcursor}/share/icons/rose-pine-hyprcursor/hyprcursors $out/share/icons/rose-pine-cursors/
    sed 's/^name = .*/name = rose-pine-cursors/' ${pkgs.rose-pine-hyprcursor}/share/icons/rose-pine-hyprcursor/manifest.hl > $out/share/icons/rose-pine-cursors/manifest.hl
  '';
in {
  stylix = {
    enable = true;
    autoEnable = true;
    # stylix compares itself against the home-manager it sees; the flake pins
    # home-manager independently of stylix's own pin, so the check fires on
    # every evaluation even though the two are compatible.
    enableReleaseChecks = false;
    polarity = "dark";
    # The palette is vendored next to this file rather than taken from
    # pkgs.base16-schemes: `"${pkgs.base16-schemes}/..."` is a store-path string
    # that base16.nix reads with `builtins.readFile`, so evaluating the palette
    # has to realise a derivation (import-from-derivation). That works only
    # where the package is already built; on a cold CI runner
    # `nix flake check --no-build` refuses it. A path literal is read as plain
    # source, with no build and no store lookup.
    base16Scheme = ./rose-pine.yaml;

    cursor = {
      package = rosePineCursors;
      name = "rose-pine-cursors";
      size = 24;
    };

    icons = {
      enable = true;
      package = pkgs.rose-pine-icon-theme;
      dark = "rose-pine";
      light = "rose-pine-dawn";
    };

    # Stylix only auto-enables its Qt target when Home Manager is driven by
    # NixOS (modules/qt/hm.nix: autoEnable = nixosConfig != null). Enable it
    # here as well so the standalone home profile gets the same qt5ct/Kvantum
    # setup as the system profile.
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
}
