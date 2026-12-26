# Boot: systemd-boot, CachyOS kernel, sysctls and the sched-ext scheduler.
# Background: docs/core.md
{pkgs, ...}: {
  boot = {
    loader = {
      systemd-boot = {
        enable = true;
        configurationLimit = 10;
        # No password on systemd-boot: the editor would allow init=/bin/sh.
        editor = false;
      };
      efi.canTouchEfiVariables = true;
      timeout = 2;
    };

    kernelPackages = pkgs.linuxPackages_cachyos;

    # zram already compresses pages, so disable zswap. nowatchdog turns off the
    # NMI watchdog and lockup detector (no trace on a hang; remove to debug).
    kernelParams = ["zswap.enabled=0" "nowatchdog"];

    kernel.sysctl = {
      "kernel.sysrq" = 0;
      "net.core.default_qdisc" = "fq";
      "net.ipv4.tcp_congestion_control" = "bbr3";
      "net.ipv4.tcp_mtu_probing" = 1;
      # zram swap: no readahead, prefer compressed anonymous pages.
      "vm.page-cluster" = 0;
      "vm.swappiness" = 100;
    };

    # THP in madvise mode only ("always" inflates memory); hugetlb=1 makes
    # malloc opt in.
    kernel.sysfs.kernel.mm.transparent_hugepage = {
      enabled = "madvise";
      defrag = "defer+madvise";
    };
  };

  # scx_flow ranks waking tasks (games, audio, compositor) ahead of long CPU
  # work; the kernel falls back to its default if it stops.
  services.scx-loader = {
    enable = true;
    config.default_sched = "scx_flow";
  };
}
