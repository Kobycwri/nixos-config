# Hardware for host `nixos`: disks, mount points and CPU/module settings.
# Hand-maintained (originally from nixos-generate-config).
# Background: docs/host.md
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

  hardware.cpu.amd.updateMicrocode = true;

  # No software I/O scheduler overhead on NVMe; other disks keep the default.
  hardware.block.scheduler."nvme[0-9]*" = "none";
}
