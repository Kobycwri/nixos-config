{ pkgs, inputs, ... }:

{
  imports = [
    ./autoclicker.nix
  ];

  environment.systemPackages = with pkgs; [
    prismlauncher
    inputs.quadra.packages.${pkgs.stdenv.hostPlatform.system}.quadra
    inputs.nightcap.packages.${pkgs.stdenv.hostPlatform.system}.default
    inputs.fleasion.packages.${pkgs.stdenv.hostPlatform.system}.default
  ];

  programs.steam.enable = true;
  programs.gpu-screen-recorder.enable = true;
  programs.gamemode.enable = true;
}
