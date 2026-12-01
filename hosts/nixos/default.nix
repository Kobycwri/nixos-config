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
    ./home-manager.nix
  ];

  system.stateVersion = "26.05";
}
