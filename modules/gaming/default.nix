# Gaming stack: Steam, gamescope and the launcher front-ends (ASSella for
# Steam library installs, Heroic, Prism, faugus-launcher for non-Steam games,
# Quadra, nightcap). Proton builds are linked
# into Steam's compatibilitytools.d by home/programs/steam.nix; autoclicker.nix
# adds the device access theclicker needs; SLSsteam is loaded into Steam's
# environment with LD_AUDIT.
{
  config,
  lib,
  pkgs,
  inputs,
  localBuild,
  ...
}: let
  system = pkgs.stdenv.hostPlatform.system;

  # faugus-launcher's List window is fixed at 430x610 (upstream #998) and its
  # page-fitting check treats Hyprland's forced maximized state as real, so
  # Settings and dialog pages stay clipped (#1161). The patch makes List mode
  # resizable, opens it at the width of its pages, and lets pages fit on
  # Hyprland, so SUPER + right click can resize it.
  faugusLauncher = pkgs.faugus-launcher.overrideAttrs (old: {
    patches = (old.patches or []) ++ [./faugus-launcher-hyprland-resize.patch];
  });

  # SLSsteam (the sls-steam input) hooks the Steam client. The upstream NixOS
  # instructions load it into the Steam FHS with LD_AUDIT, pointing at the
  # SLSsteam.so the package installs at its store root; home/programs/steam.nix
  # links the same binary at ~/.local/share/SLSsteam/SLSsteam.so so ASSella can
  # detect it. It compiles locally, so it gets the same build opt-in as the
  # other local packages; upstream's Makefile hardcodes g++ and its linker
  # flags, so the mold flag is unused.
  slsSteam = localBuild pkgs inputs.sls-steam.packages.${system}.sls-steam;

  # ASSella, the maintained fork of ACCELA, has no flake or nixpkgs package.
  # Fetch its pinned release AppImage and wrap it in an FHS like the old
  # enter-the-wired ACCELA package. The AppImage carries its own Python/Qt
  # runtime; xcb-util-cursor and zstd are the libraries Qt needs from outside.
  assella = let
    pname = "assella";
    version = "3.2.1";
    src = pkgs.fetchurl {
      url = "https://github.com/niwia/ASSella/releases/download/v${version}/ASSella.AppImage";
      hash = "sha256-4PcIR72i6c7cuK20U6UcQVtCXaSLU9giYz8eoDvtl3I=";
    };
    appimageContents = pkgs.appimageTools.extract {inherit pname version src;};
  in
    pkgs.appimageTools.wrapType2 {
      inherit pname version src;
      extraPkgs = p:
        with p; [
          xcb-util-cursor
          zstd
        ];
      extraInstallCommands = ''
        install -m 444 -D "${appimageContents}/assella.png" "$out/share/icons/hicolor/256x256/apps/assella.png"
        install -m 444 -D "${appimageContents}/assella.svg" "$out/share/icons/hicolor/scalable/apps/assella.svg"
        install -m 444 -D "${appimageContents}/assella.desktop" "$out/share/applications/assella.desktop"
        substituteInPlace "$out/share/applications/assella.desktop" \
          --replace-fail 'Exec=AppRun %U' 'Exec=assella %U'
      '';
      meta = with lib; {
        description = "Steam game and depot management suite (fork of ACCELA)";
        homepage = "https://github.com/niwia/ASSella";
        license = licenses.gpl3Only;
        platforms = ["x86_64-linux"];
        mainProgram = "assella";
      };
    };
in {
  imports = [
    ./autoclicker.nix
  ];

  environment.systemPackages = with pkgs; [
    prismlauncher
    heroic
    faugusLauncher
    # ASSella downloads Steam depots and registers the games in the Steam
    # library through SLSsteam; faugus-launcher stays for non-Steam games.
    assella
    # No Wine or winetricks: Proton (through Steam, Heroic and faugus-launcher)
    # is the only way Windows games run here. Re-add both if a plain Wine prefix
    # is ever needed; winetricks drives Wine and is useless without it.
    (localBuild pkgs inputs.quadra.packages.${system}.quadra)
    # Both Nightcap editions. The Mac client keeps its state under
    # ~/.config/nightcap and ~/.local/share/nightcap, the Android one (binary
    # `mocktail`) under ~/.config/mocktail and ~/.local/share/mocktail, so the
    # two can be installed and run side by side.
    inputs.nightcap.packages.${system}.default
    (localBuild pkgs inputs.nightcap-android.packages.${system}.default)
    # osu!lazer from the release AppImage. The source build (`osu-lazer`) has
    # no score submission and no multiplayer; this one wraps the official
    # binary, which has both. Unfree, already allowed in modules/core/default.nix.
    osu-lazer-bin
  ];

  hardware.graphics.enable32Bit = true;

  # Proton-CachyOS and Proton-GE both use Wine's Wayland driver when this is
  # set. XWayland stays enabled for the X11-only apps; a launch can still
  # override this with PROTON_ENABLE_WAYLAND=0.
  environment.sessionVariables.PROTON_ENABLE_WAYLAND = "1";

  # Proton 11 (both Proton-CachyOS and Proton-GE) uses NTSync by default when
  # /dev/ntsync exists, and falls back to FSync/ESync otherwise. The CachyOS
  # kernel builds it as a module (CONFIG_NTSYNC=m) with no autoload alias, so
  # load it at boot. A launch can opt out with PROTON_NO_NTSYNC=1.
  boot.kernelModules = ["ntsync"];

  programs = {
    steam = {
      enable = true;
      # SLSsteam is an audit library the Steam client loads before its other
      # libraries (the NixOS install from the SLSsteam wiki).
      package = pkgs.steam.override {
        extraEnv.LD_AUDIT = "${slsSteam}/SLSsteam.so";
      };
      # Steam runs inside an FHS that only includes packages from its own closure,
      # so Chromium cannot find the Catppuccin cursor theme from the home profile
      # (nixpkgs#437281). Append it to the Steam environment so it is also under
      # /share/icons there; mkAfter keeps the module's font packages in the list.
      extraPackages = lib.mkAfter [config.stylix.cursor.package];
    };

    gpu-screen-recorder.enable = true;
    gamemode = {
      enable = true;
      # Raise the game process above the desktop while it runs, and pin the
      # CPU to the performance governor (the governor that was active before
      # the game is restored afterwards). The GPU section is not set: its
      # NVIDIA options need an X11 display with Coolbits, which Wayland does
      # not provide, and the card boosts on its own during a game.
      settings.general = {
        renice = 10;
        desiredgov = "performance";
      };
    };

    # No capSysNice: its security wrapper cannot gain the file capability
    # inside Nightcap's bubblewrap FHS, so gamescope dies at once. GameMode
    # already raises the game's priority; gamescope keeps its rendering work.
    # enableWsi adds gamescope-wsi (32- and 64-bit) to the Vulkan layer stack,
    # so Vulkan games present directly to gamescope, including on NVIDIA.
    # Default to a 1080p internal image integer-scaled to the 4K panel in
    # fullscreen; a launch can override the size or scale flags, but -f stays on.
    gamescope = {
      enable = true;
      enableWsi = true;
      args = [
        "-w"
        "1920"
        "-h"
        "1080"
        "-W"
        "3840"
        "-H"
        "2160"
        "-S"
        "integer"
        "-f"
      ];
    };
  };
}
