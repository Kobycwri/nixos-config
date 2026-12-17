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

  # Tune glibc malloc for the user session: cap per-thread arenas at 8. The
  # glibc default on 64-bit is 8 per core, so 48 on this 6-core host; 8 gives
  # one arena per core plus two slots of headroom without the 48-arena memory
  # reserve. Keep the trim and mmap thresholds static at 128 KiB (glibc
  # otherwise grows them dynamically, up to 64 MiB trim and 32 MiB mmap), and
  # set hugetlb=1 so malloc marks large allocations with MADV_HUGEPAGE. THP
  # itself stays madvise-only in boot.nix, so huge pages are used only for
  # memory that asks for them; hugetlb=2 (preallocated MAP_HUGETLB pages) is
  # not used.
  #
  # NIX_CFLAGS_LINK_<target> makes Nix's compiler wrappers use mold for
  # interactive builds. The Nix daemon does not inherit session variables:
  # cached Nix builds keep their cache hits, and the packages this repo
  # compiles locally opt in with the same flag in their own derivations. Those
  # local builds also set tcache_max=32 KiB in their build env (not here), so
  # compilation gets larger per-thread caches without long-lived desktop
  # processes retaining that memory.
  environment.sessionVariables = {
    GLIBC_TUNABLES = "glibc.malloc.arena_max=8:glibc.malloc.trim_threshold=131072:glibc.malloc.mmap_threshold=131072:glibc.malloc.hugetlb=1";
    "NIX_CFLAGS_LINK_${pkgs.stdenv.cc.suffixSalt}" = "-fuse-ld=mold";
  };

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
    # Linker used by the session compiler wrappers and the local source builds.
    mold
    compsize
    dash
    # bash is not /bin/sh (that is dash) and no home/scripts script needs it;
    # it stays for compatibility with scripts that ask for it, including
    # scripts/check.sh's `#!/usr/bin/env bash`.
    bash
  ];
}
