{ pkgs, ... }:

{
  home.file = {
    ".local/share/Steam/compatibilitytools.d/Proton-CachyOS".source =
      pkgs.proton-cachyos_x86_64_v3.steamcompattool;

    ".local/share/Steam/compatibilitytools.d/Proton-GE".source =
      pkgs.proton-ge-bin.steamcompattool;
  };
}
