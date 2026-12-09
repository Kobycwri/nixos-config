# Core system settings: boot, locale, networking policy, secrets, shell and
# users, plus the system-wide switches (flakes, unfree packages, firmware,
# nix-ld) that belong to no smaller group. Values that name this machine live
# in hosts/<host>/, not here.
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
    # root's interactive tools stay system-wide; the user-facing ones
    # (fastfetch, nvtop, dust) live in home/programs/default.nix.
    btop-cuda
    android-tools
    unzip
    _7zz
    libarchive
    compsize
    dash
    # bash is not /bin/sh (that is dash) and no home/scripts script needs it;
    # it stays for compatibility with scripts that ask for it, including
    # scripts/check.sh's `#!/usr/bin/env bash`.
    bash
  ];
}
