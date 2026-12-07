{ ... }:

{
  imports = [
    ./hardware-configuration.nix
    ./fs.nix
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
