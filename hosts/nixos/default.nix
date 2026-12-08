# Host `nixos`: assembles the shared modules for this machine.
{...}: {
  imports = [
    # Machine-specific hardware and filesystem layout
    ./hardware.nix
    ./filesystems.nix

    # Shared modules (modules/*/default.nix pulls in the rest of each group)
    ../../modules/core
    ../../modules/hardware
    ../../modules/desktop
    ../../modules/gaming
    ../../modules/services
    ../../modules/agents

    ./home-manager.nix
  ];

  system.stateVersion = "26.05";
}
