# Host `nixos`: the recipe of features this machine uses.
# Background: docs/host.md
{...}: {
  imports = [
    # Machine-specific hardware, filesystem layout, networking and peripherals
    ./hardware.nix
    ./filesystems.nix
    ./network.nix
    ./peripherals.nix

    # Host user: login name and personal settings
    ./user.nix

    # Core system and base user profile (imports boot, locale, networking,
    # shell, users and home)
    ../../modules/core

    # Hardware support
    ../../modules/hardware/nvidia.nix

    # Desktop: audio, Hyprland (also imports themes and session tools) and the
    # shell parts (bar, notifications, launcher, lock, idle, wallpaper)
    ../../modules/desktop/audio.nix
    ../../modules/desktop/hyprland.nix
    ../../modules/desktop/shell.nix

    # Gaming: Steam and the launchers (both import the shared gaming base),
    # autoclicker, Amethyst and Fleasion
    ../../modules/gaming/games.nix
    ../../modules/gaming/steam.nix
    ../../modules/gaming/autoclicker.nix
    ../../modules/gaming/amethyst.nix
    ../../modules/gaming/fleasion.nix

    # Coding agents and local LLM
    ../../modules/agents/freebuff.nix
    ../../modules/agents/llm.nix
    ../../modules/agents/nix-index.nix

    # Music stack
    ../../modules/music

    # User applications
    ../../modules/apps/browsers.nix
    ../../modules/apps/protonvpn.nix
    ../../modules/apps/coding.nix
    ../../modules/apps/cli.nix
    ../../modules/apps/kari.nix
    ../../modules/apps/yapfast.nix

    # Background services
    ../../modules/services/gc.nix
    ../../modules/services/keyrings.nix

    # Turn home-manager on (feature modules attach their user settings to
    # home-manager.users.<primaryUser>)
    ./home-manager.nix
  ];

  # Single platform source, shared with flake.nix.
  nixpkgs.hostPlatform = import ./platform.nix;

  # Build CUDA only for this GPU (compute capability 7.5); nixpkgs' default
  # ten architectures have no cache and compile here.
  nixpkgs.config.cudaCapabilities = ["7.5"];

  system.stateVersion = "26.05";

  # Rebuilds yield to interactive work.
  systemd.services.nix-daemon.serviceConfig.Nice = 10;
}
