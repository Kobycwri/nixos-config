# Gaming stack: Steam, gamescope, MangoHud and the launcher front-ends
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
    # No Wine or winetricks: Proton (through Steam, Heroic and faugus-launcher)
    # is the only way Windows games run here. Re-add both if a plain Wine prefix
    # is ever needed; winetricks drives Wine and is useless without it.
    inputs.quadra.packages.${pkgs.stdenv.hostPlatform.system}.quadra
    # Both Nightcap editions. The Mac client keeps its state under
    # ~/.config/nightcap and ~/.local/share/nightcap, the Android one (binary
    # `mocktail`) under ~/.config/mocktail and ~/.local/share/mocktail, so the
    # two can be installed and run side by side.
    inputs.nightcap.packages.${pkgs.stdenv.hostPlatform.system}.default
    inputs.nightcap-android.packages.${pkgs.stdenv.hostPlatform.system}.default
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
