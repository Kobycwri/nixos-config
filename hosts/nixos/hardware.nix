# Hardware for host `nixos`: disks, kernel modules and CPU settings.
# Originally produced by nixos-generate-config; it is a normal, hand-maintained
# module now, so edit it directly when the hardware or partitioning changes.
# `nixos-generate-config --show-hardware-config` still prints a fresh copy if
# you ever want to diff against one.
{
  config,
  lib,
  modulesPath,
  ...
}: {
  imports = [
    (modulesPath + "/installer/scan/not-detected.nix")
  ];

  boot = {
    initrd.availableKernelModules = ["nvme" "xhci_pci" "ahci" "usbhid" "usb_storage" "sd_mod" "sr_mod"];
    initrd.kernelModules = [];
    kernelModules = ["kvm-amd"];
    extraModulePackages = [];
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

  swapDevices = [];

  # The platform is declared once, in hosts/nixos/default.nix
  # (`nixpkgs.hostPlatform`); this file only describes the hardware itself.
  hardware.cpu.amd.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;
}
