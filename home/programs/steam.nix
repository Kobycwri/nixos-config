# Shared Proton builds for Steam, faugus-launcher and heroic: none of the three
# can be pointed at an existing Proton tree, so it is linked into Steam's
# compatibilitytools.d once instead of each launcher downloading its own copy.
#
# CachyOS comes from the chaotic input, GE from nixpkgs, so both are pinned by
# flake.lock: updating either input is what moves Proton. This host keeps the
# x86-64-v3 CachyOS build; the generic build is only a fallback so the profile
# still evaluates on CPUs without AVX2.
{pkgs, ...}: let
  protonCachyos = pkgs.proton-cachyos-bin_x86_64_v3 or pkgs.proton-cachyos-bin;
in {
  home.file = {
    ".local/share/Steam/compatibilitytools.d/Proton-CachyOS".source =
      protonCachyos.steamcompattool;

    ".local/share/Steam/compatibilitytools.d/Proton-GE".source =
      pkgs.proton-ge-bin.steamcompattool;
  };
}
