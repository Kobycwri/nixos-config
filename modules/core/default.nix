{pkgs, ...}: {
  imports = [
    ./boot.nix
    ./locale.nix
    ./networking.nix
    ./secrets.nix
    ./shell.nix
    ./users.nix
  ];

  nix.settings.experimental-features = ["nix-command" "flakes"];
  nix.settings.auto-optimise-store = true;

  nixpkgs.config.allowUnfree = true;
  hardware.enableRedistributableFirmware = true;

  programs.nix-ld.enable = true;

  environment.systemPackages = with pkgs; [
    wget
    git
    htop
    btop-cuda
    fastfetch
    nvtop
    android-tools
    unzip
    _7zz
    libarchive
    dust
    compsize
    dash
    bash
  ];
}
