# Hardware for host `nixos`: disks, kernel modules and CPU settings.
# Originally produced by nixos-generate-config; it is a normal, hand-maintained
# module now, so edit it directly when the hardware or partitioning changes.
# `nixos-generate-config --show-hardware-config` still prints a fresh copy if
# you ever want to diff against one.
{modulesPath, ...}: {
  imports = [
    (modulesPath + "/installer/scan/not-detected.nix")
  ];

  boot = {
    initrd.availableKernelModules = ["nvme" "xhci_pci" "ahci" "usbhid" "usb_storage" "sd_mod" "sr_mod"];
    kernelModules = ["kvm-amd"];
  };

  fileSystems = {
    "/" = {
      device = "/dev/disk/by-uuid/33aadf93-42c7-4de5-9420-11bddae558cf";
      fsType = "btrfs";
    };

    "/home" = {
      device = "/dev/disk/by-uuid/33aadf93-42c7-4de5-9420-11bddae558cf";
      fsType = "btrfs";
      options = ["subvol=home"];
    };

    "/nix" = {
      device = "/dev/disk/by-uuid/33aadf93-42c7-4de5-9420-11bddae558cf";
      fsType = "btrfs";
      options = ["subvol=nix"];
    };

    "/boot" = {
      device = "/dev/disk/by-uuid/39D5-25C0";
      fsType = "vfat";
      options = ["fmask=0077" "dmask=0077"];
    };
  };

  # The platform is declared once, in hosts/nixos/platform.nix; this file only
  # describes the hardware itself. CPU microcode updates are on by default in
  # nixpkgs; stated explicitly because they matter for this CPU's errata.
  hardware.cpu.amd.updateMicrocode = true;

  # NVMe disks need no I/O reordering: the `none` scheduler removes the
  # software scheduler overhead. Other disks keep the kernel default.
  hardware.block.scheduler."nvme[0-9]*" = "none";
}
