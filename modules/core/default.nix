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

  # Deduplicate the store on a timer (replaces the deprecated
  # nix.settings.auto-optimise-store); collecting old paths is handled by
  # modules/services/gc.nix.
  nix.optimise.automatic = true;

  nixpkgs.config.allowUnfree = true;
  hardware.enableRedistributableFirmware = true;

  # Run prebuilt (FHS) binaries that nixpkgs does not wrap, e.g. downloaded
  # release tarballs. Nix-packaged tools such as Zed's language servers are
  # reached through their own PATH instead (see home/programs/coding.nix).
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
