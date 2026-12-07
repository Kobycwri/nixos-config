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

  hardware.graphics = {
    enable32Bit = true;
  };

  programs.steam.enable = true;

  programs.gpu-screen-recorder.enable = true;
  programs.gamemode.enable = true;

  programs.gamescope = {
    enable = true;
    capSysNice = true;
  };
}
