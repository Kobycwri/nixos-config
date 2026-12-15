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

  # CUDA only has to run on the one GPU this machine has: a GTX 1660 SUPER is
  # TU116, compute capability 7.5. Without this nixpkgs targets ten
  # architectures (75;80;86;89;90;100;103;107;120;121), and cache.nixos.org
  # serves no CUDA build, so every one of them is compiled here — that is where
  # the hour-long llama.cpp build goes. Naming the single capability leaves the
  # one that can actually run.
  nixpkgs.config.cudaCapabilities = ["7.5"];

  system.stateVersion = "26.05";

  # nixos-rebuild builds through nix-daemon: let it use all six cores when the
  # machine is idle, but run it at nice 10 so interactive work preempts it.
  systemd.services.nix-daemon.serviceConfig.Nice = 10;
}
