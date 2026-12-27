# Shared gaming base: 32-bit graphics, Proton's Wayland/NTSync setup, GameMode,
# gamescope, MangoHud and the shared Proton links. Steam and the game launchers
# import this. Background: docs/gaming.md
{
  config,
  pkgs,
  localBuild,
  ...
}: let
  # Proton-CachyOS (chaotic input) and Proton-GE (nixpkgs). x86-64-v3 is used
  # when available.
  protonCachyos = pkgs.proton-cachyos-bin_x86_64_v3 or pkgs.proton-cachyos-bin;

  # Local backports: PR #2638 (cursor size), PR #2442 (pointer speed),
  # PR #2526 (key repeat from the host) and PR #1841 (explicit sync on NVIDIA).
  # One patch per upstream change, easy to drop when merged. Background:
  # docs/gaming.md.
  gamescope = localBuild pkgs (pkgs.gamescope.overrideAttrs (old: {
    patches =
      (old.patches or [])
      ++ [
        ./gamescope-cursor-scale.patch
        ./gamescope-mouse-speed.patch
        ./gamescope-keyboard-repeat.patch
        ./gamescope-explicit-sync.patch
      ];
  }));
in {
  hardware.graphics.enable32Bit = true;

  # Proton-CachyOS and Proton-GE use Wine's Wayland driver; XWayland stays on.
  environment.sessionVariables.PROTON_ENABLE_WAYLAND = "1";

  # The CachyOS kernel builds NTSync as a module with no autoload alias.
  boot.kernelModules = ["ntsync"];

  programs = {
    gamemode = {
      enable = true;
      settings.general = {
        renice = 10;
        desiredgov = "performance";
      };
    };

    gamescope = {
      enable = true;
      enableWsi = true;
      package = gamescope;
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

  home-manager.users.${config.primaryUser} = {pkgs, ...}: {
    home.file = {
      ".local/share/Steam/compatibilitytools.d/Proton-CachyOS".source =
        protonCachyos.steamcompattool;
      ".local/share/Steam/compatibilitytools.d/Proton-GE".source =
        pkgs.proton-ge-bin.steamcompattool;
    };

    programs.mangohud = {
      enable = true;
      settings = {
        # 24 px (default) times the monitor's 1.5 scale.
        font_size = 36;
        font_size_text = 36;
        vram = true;
        ram = true;
        gpu_temp = true;
        gpu_power = true;
        gpu_core_clock = true;
        gpu_mem_clock = true;
        cpu_temp = true;
        cpu_power = true;
        gamemode = true;
      };
    };
  };
}
