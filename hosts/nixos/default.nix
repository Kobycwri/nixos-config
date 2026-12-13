# Host `nixos`: assembles the shared modules for this machine.
{...}: {
  imports = [
    # Machine-specific hardware, filesystem layout and networking
    ./hardware.nix
    ./filesystems.nix
    ./network.nix
    ./peripherals.nix

    # Shared modules (modules/*/default.nix pulls in the rest of each group)
    ../../modules/core
    ../../modules/hardware
    ../../modules/desktop
    ../../modules/gaming
    ../../modules/services
    ../../modules/agents

    ./home-manager.nix
  ];

  # The one place this host's architecture is set (./platform.nix).
  # `nixosSystem` in flake.nix takes no `system`, so it is read from here; an
  # arm64 machine only needs its own hardware modules and that file.
  nixpkgs.hostPlatform = import ./platform.nix;

  system.stateVersion = "26.05";

  # nixos-rebuild builds through nix-daemon, so keep it on five of this
  # machine's six cores and leave CPU 5 free for the session.
  systemd.services.nix-daemon.serviceConfig.CPUAffinity = "0-4";
}
