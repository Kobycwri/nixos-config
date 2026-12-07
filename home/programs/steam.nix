# Fix for faugus-launcher and heroic not supporting an env to reduce compattool duplications
{pkgs, ...}: {
  home.file = {
    ".local/share/Steam/compatibilitytools.d/Proton-CachyOS".source =
      pkgs.proton-cachyos-bin_x86_64_v3.steamcompattool;

    ".local/share/Steam/compatibilitytools.d/Proton-GE".source =
      pkgs.proton-ge-bin.steamcompattool;
  };
}
