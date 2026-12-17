# Gaming stack: Steam, gamescope, MangoHud and the launcher front-ends
# (Heroic, Prism, faugus-launcher, Quadra, nightcap). Proton builds are linked
# into Steam's compatibilitytools.d by home/programs/steam.nix; autoclicker.nix
# adds the device access theclicker needs.
{
  config,
  lib,
  pkgs,
  inputs,
  ...
}: let
  system = pkgs.stdenv.hostPlatform.system;

  # Quadra and the Android nightcap compile locally; opt their derivations in
  # to mold and a 32 KiB tcache during the build without changing nixpkgs'
  # stdenv (which would invalidate every cached package).
  localBuild = drv:
    drv.overrideAttrs (old: {
      env =
        (old.env or {})
        // {
          NIX_CFLAGS_LINK = "-fuse-ld=mold";
          GLIBC_TUNABLES = "glibc.malloc.tcache_max=32768";
        };
      nativeBuildInputs = (old.nativeBuildInputs or []) ++ [pkgs.mold];
    });
in {
  imports = [
    ./autoclicker.nix
  ];

  environment.systemPackages = with pkgs; [
    prismlauncher
    heroic
    faugus-launcher
    mangohud
    # No Wine or winetricks: Proton (through Steam, Heroic and faugus-launcher)
    # is the only way Windows games run here. Re-add both if a plain Wine prefix
    # is ever needed; winetricks drives Wine and is useless without it.
    (localBuild inputs.quadra.packages.${system}.quadra)
    # Both Nightcap editions. The Mac client keeps its state under
    # ~/.config/nightcap and ~/.local/share/nightcap, the Android one (binary
    # `mocktail`) under ~/.config/mocktail and ~/.local/share/mocktail, so the
    # two can be installed and run side by side.
    inputs.nightcap.packages.${system}.default
    (localBuild inputs.nightcap-android.packages.${system}.default)
  ];

  hardware.graphics.enable32Bit = true;

  programs = {
    steam.enable = true;
    # Steam runs inside an FHS that only includes packages from its own closure,
    # so Chromium cannot find the Catppuccin cursor theme from the home profile
    # (nixpkgs#437281). Append it to the Steam environment so it is also under
    # /share/icons there; mkAfter keeps the module's font packages in the list.
    steam.extraPackages = lib.mkAfter [config.stylix.cursor.package];

    gpu-screen-recorder.enable = true;
    gamemode.enable = true;

    gamescope = {
      enable = true;
      capSysNice = true;
    };
  };
}
