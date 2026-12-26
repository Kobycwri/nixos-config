# Core system defaults: Nix settings, base packages and session tuning.
# Background: docs/core.md
{pkgs, ...}: {
  imports = [
    ./boot.nix
    ./home.nix
    ./locale.nix
    ./networking.nix
    ./shell.nix
    ./users.nix
  ];

  nix = {
    settings = {
      experimental-features = ["nix-command" "flakes"];
      # Auto-collect when free space drops below 5 GiB; stop at 20 GiB.
      min-free = 5 * 1024 * 1024 * 1024;
      max-free = 20 * 1024 * 1024 * 1024;
    };

    # GitHub token lives outside the store (root-only, 0400).
    # The daemon reads it at start, so it must exist before the first switch.
    extraOptions = ''
      !include /etc/nix/access-tokens.conf
    '';

    # Deduplicate the store on a timer (replaces auto-optimise-store).
    optimise.automatic = true;
  };

  # The systemd ssh proxy include appears as `nobody` in a rootless sandbox
  # and makes ssh fail; nothing here uses it.
  programs.ssh.systemd-ssh-proxy.enable = false;

  nixpkgs.config.allowUnfree = true;
  hardware.enableRedistributableFirmware = true;

  # Cap the journal at 1 GiB (systemd default can reach 4 GiB).
  services.journald.settings.Journal.SystemMaxUse = "1G";

  # Session malloc: 8 arenas, fixed 128 KiB thresholds, THP opt-in (hugetlb=1);
  # mold for interactive compiles. Details: docs/core.md.
  environment.sessionVariables = {
    GLIBC_TUNABLES = "glibc.malloc.arena_max=8:glibc.malloc.trim_threshold=131072:glibc.malloc.mmap_threshold=131072:glibc.malloc.hugetlb=1";
    "NIX_CFLAGS_LINK_${pkgs.stdenv.cc.suffixSalt}" = "-fuse-ld=mold";
  };

  # Run prebuilt (FHS) binaries that nixpkgs does not wrap.
  programs.nix-ld.enable = true;

  environment.systemPackages = with pkgs; [
    wget
    git
    # Root's tools stay system-wide; user-facing ones live in modules/apps.
    btop-cuda
    libarchive
    # 7zz backs Yazi's archive preview; -rar adds the unfree RAR codecs.
    _7zz-rar
    mold
    compsize
    dash
  ];
}
