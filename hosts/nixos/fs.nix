{
  # Applied to the 3 Btrfs mount points from your hardware-configuration.nix.
  # NixOS automatically merges these with "subvol=home" and "subvol=nix".
  # (Change "compress=zstd:1" to "compress-force=zstd:1" if you prefer max space savings.)
  fileSystems."/".options = [ "compress=zstd:1" "noatime" ];
  fileSystems."/home".options = [ "compress=zstd:1" "noatime" ];
  fileSystems."/nix".options = [ "compress=zstd:1" "noatime" ];

  # Monthly background checksum verification (scrubbing "/" checks the whole NVMe once)
  services.btrfs.autoScrub = {
    enable = true;
    interval = "monthly";
    fileSystems = [ "/" ];
  };

  zramSwap.enable = true;
}
