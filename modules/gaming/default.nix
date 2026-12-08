# Gaming stack: Steam, gamescope, MangoHud, Wine and the launcher front-ends
# (Heroic, Prism, faugus-launcher, Quadra, nightcap). Proton builds are linked
# into Steam's compatibilitytools.d by home/programs/steam.nix; autoclicker.nix
# adds the device access theclicker needs.
{
  pkgs,
  inputs,
  ...
}: {
  imports = [
    ./autoclicker.nix
  ];

  environment.systemPackages = with pkgs; [
    prismlauncher
    heroic
    faugus-launcher
    mangohud
    wineWow64Packages.full
    winetricks
    inputs.quadra.packages.${pkgs.stdenv.hostPlatform.system}.quadra
    inputs.nightcap.packages.${pkgs.stdenv.hostPlatform.system}.default
  ];

  hardware.graphics.enable32Bit = true;

  programs = {
    steam.enable = true;

    gpu-screen-recorder.enable = true;
    gamemode.enable = true;

    gamescope = {
      enable = true;
      capSysNice = true;
    };
  };
}
