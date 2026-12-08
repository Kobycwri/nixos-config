# Host `nixos`: assembles the shared modules for this machine.
{...}: {
  imports = [
    # Machine-specific hardware, filesystem layout and networking
    ./hardware.nix
    ./filesystems.nix
    ./network.nix

    # Shared modules (modules/*/default.nix pulls in the rest of each group)
    ../../modules/core
    ../../modules/hardware
    ../../modules/desktop
    ../../modules/gaming
    ../../modules/services
    ../../modules/agents

    ./home-manager.nix
  ];

  # The one place this host's architecture is set. `nixosSystem` in flake.nix
  # takes no `system`, so it is read from here; an arm64 machine only needs its
  # own hardware modules and this line.
  nixpkgs.hostPlatform = "x86_64-linux";

  system.stateVersion = "26.05";
}
