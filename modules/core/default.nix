# Core system settings: boot, locale, networking policy, shell and users, plus
# the system-wide switches (flakes, unfree packages, firmware, nix-ld) that
# belong to no smaller group. Values that name this machine live in hosts/<host>/,
# not here.
{pkgs, ...}: {
  imports = [
    ./boot.nix
    ./locale.nix
    ./networking.nix
    ./shell.nix
    ./users.nix
  ];

  nix = {
    settings = {
      experimental-features = ["nix-command" "flakes"];
      # Collect old store paths automatically when disk space gets tight:
      # start at 5 GiB free and stop once 20 GiB are free again.
      min-free = 5 * 1024 * 1024 * 1024;
      max-free = 20 * 1024 * 1024 * 1024;
    };

    # The GitHub token is kept out of the repo and out of the store: this file
    # is maintained by hand (root-only, 0400) and can be rotated without a
    # rebuild. The daemon reads it when it starts, so it must exist before the
    # first switch that introduces this line, or `nix` itself fails to start.
    extraOptions = ''
      !include /etc/nix/access-tokens.conf
    '';

    # Deduplicate the store on a timer (replaces the deprecated
    # nix.settings.auto-optimise-store); collecting old paths is handled by
    # modules/services/gc.nix.
    optimise.automatic = true;
  };

  # The client config NixOS generates includes systemd's ssh proxy snippet from
  # the store. Inside a user-namespace sandbox (bubblewrap, containers, the
  # agent box in modules/agents) root is not mapped, so that root-owned include
  # appears as `nobody` and ssh refuses to run at all with "Bad owner or
  # permissions". Nothing here uses the proxy (it serves vsock/ssh://
  # connections to systemd machines), so dropping the include keeps ssh working
  # in every sandbox at no cost on the host.
  programs.ssh.systemd-ssh-proxy.enable = false;

  nixpkgs.config.allowUnfree = true;
  hardware.enableRedistributableFirmware = true;

  # Cap the system journal at 1 GiB; systemd's default can grow to 10% of the
  # filesystem, up to 4 GiB.
  services.journald.settings.Journal.SystemMaxUse = "1G";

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
