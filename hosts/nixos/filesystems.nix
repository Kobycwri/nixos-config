# Filesystem policy for the Btrfs layout in hardware.nix: compression,
# zram-backed swap and a monthly scrub. UUIDs, subvolumes and mount points
# themselves stay in hardware.nix.
{
  # Mount options for the three Btrfs mount points declared in hardware.nix.
  # NixOS merges these with the "subvol=home" and "subvol=nix" options set there.
  # (Use "compress-force=zstd:1" instead if you prefer maximum space savings.)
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
    interval = "monthly";
    fileSystems = ["/"];
  };

  zramSwap.enable = true;
}
