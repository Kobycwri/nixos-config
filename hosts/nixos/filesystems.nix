# Btrfs policy for hardware.nix: compression, zram swap and monthly scrub.
# Background: docs/host.md
{
  # NixOS merges these with the `subvol=` options in hardware.nix.
  fileSystems = {
    "/" = {
      options = ["compress=zstd:1" "noatime"];
    };
    "/home" = {
      options = ["compress=zstd:1" "noatime"];
    };
    "/nix" = {
      options = ["compress=zstd:1" "noatime"];
    };
  };

  # Monthly background checksum verification (scrubbing "/" covers the whole NVMe)
  services.btrfs.autoScrub = {
    enable = true;
    fileSystems = ["/"];
  };

  zramSwap.enable = true;
}
