# Shared Proton builds for Steam, faugus-launcher and heroic: none of the three
# can be pointed at an existing Proton tree, so it is linked into Steam's
# compatibilitytools.d once instead of each launcher downloading its own copy.
#
# CachyOS comes from the chaotic input, GE from nixpkgs, so both are pinned by
# flake.lock: updating either input is what moves Proton. This host keeps the
# x86-64-v3 CachyOS build; the generic build is only a fallback so the profile
# still evaluates on CPUs without AVX2.
{
  config,
  lib,
  pkgs,
  ...
}: let
  protonCachyos = pkgs.proton-cachyos-bin_x86_64_v3 or pkgs.proton-cachyos-bin;

  # ASSella keeps ACCELA's Tachibana Labs/ACCELA.conf settings path, reads it
  # through QSettings and rewrites it on exit, so it must be a regular file.
  # These are the [General] keys the old enter-the-wired package seeded.
  accelaConfig = pkgs.writeText "ACCELA.conf" ''
    [General]
    auto_skip_single_choice=true
    library_mode=true
    max_downloads=16
    sls_config_management=true
    slssteam_mode=true
    use_steamless=true
  '';
in {
  home = {
    file = {
      ".local/share/Steam/compatibilitytools.d/Proton-CachyOS".source =
        protonCachyos.steamcompattool;

      ".local/share/Steam/compatibilitytools.d/Proton-GE".source =
        pkgs.proton-ge-bin.steamcompattool;
    };

    # Seed ASSella's config as a regular file so ASSella can edit it in place.
    activation.seed-accela-config = lib.hm.dag.entryAfter ["writeBoundary"] ''
      configFile="${config.xdg.configHome}/Tachibana Labs/ACCELA.conf"
      if [ ! -e "$configFile" ]; then
        ${pkgs.coreutils}/bin/install -Dm644 ${accelaConfig} "$configFile"
      fi
    '';
  };
}
