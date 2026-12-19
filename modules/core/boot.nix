# Boot: systemd-boot, the CachyOS kernel, sysctl tuning and the sched-ext CPU
# scheduler. The kernel comes from the `chaotic` input (nixpkgs has no
# `linuxPackages_cachyos`), and BBR3 congestion control is one of its features.
{pkgs, ...}: {
  boot = {
    loader = {
      systemd-boot = {
        enable = true;
        configurationLimit = 10;
        # systemd-boot has no password; leaving the editor on means anyone at
        # the keyboard can boot with init=/bin/sh and read root's files.
        editor = false;
      };
      efi.canTouchEfiVariables = true;
      # Seconds the systemd-boot menu waits before booting the default entry.
      timeout = 2;
    };

    kernelPackages = pkgs.linuxPackages_cachyos;

    # zram is the only swap device and already compresses pages. The CachyOS
    # kernel defaults zswap on, which would compress pages once before zram
    # compresses them again and keep zram from being used effectively.
    # nowatchdog turns off the NMI watchdog (it permanently holds a hardware
    # performance counter) and the timer lockup detector. A hung system then
    # gives no lockup warning or stack trace; remove it to debug a lockup.
    kernelParams = ["zswap.enabled=0" "nowatchdog"];

    kernel.sysctl = {
      "kernel.sysrq" = 0;
      "net.core.default_qdisc" = "fq";
      "net.ipv4.tcp_congestion_control" = "bbr3";
      "net.ipv4.tcp_mtu_probing" = 1;
      # zram is RAM-backed swap: no swap readahead, and prefer compressed
      # anonymous pages to dropping page cache.
      "vm.page-cluster" = 0;
      "vm.swappiness" = 100;
    };

    # Transparent Huge Pages in madvise mode only: "always" inflates resident
    # memory and compaction work. glibc.malloc.hugetlb=1 in the session then
    # marks malloc heap memory with MADV_HUGEPAGE, so only opt-in memory gets
    # huge pages. The sysfs writer applies both values once the kernel exposes
    # them.
    kernel.sysfs.kernel.mm.transparent_hugepage = {
      enabled = "madvise";
      defrag = "defer+madvise";
    };
  };

  # scx_flow: a sched-ext scheduler that ranks tasks by a latency score, so
  # short tasks that wake often (games, audio, compositor) run ahead of long
  # CPU work such as builds. scx_loader starts it on boot; the kernel falls
  # back to its default scheduler if scx_flow stops.
  services.scx-loader = {
    enable = true;
    config.default_sched = "scx_flow";
  };
}
