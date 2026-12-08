# Boot: systemd-boot, the CachyOS kernel and this machine's sysctl tuning.
# The kernel comes from the `chaotic` input (nixpkgs has no
# `linuxPackages_cachyos`), and BBR3 congestion control is one of its features.
{pkgs, ...}: {
  boot = {
    loader = {
      systemd-boot.enable = true;
      systemd-boot.configurationLimit = 10;
      efi.canTouchEfiVariables = true;
    };

    kernelPackages = pkgs.linuxPackages_cachyos;
    kernel.sysctl = {
      "kernel.sysrq" = 0;
      "net.core.default_qdisc" = "fq";
      "net.ipv4.tcp_congestion_control" = "bbr3";
      "net.ipv4.tcp_mtu_probing" = 1;
    };
  };
}
