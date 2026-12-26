# Fleasion: Roblox asset replacer from its pinned PyInstaller release file.
# Background: docs/gaming.md
{
  config,
  pkgs,
  ...
}: let
  pname = "fleasion";
  version = "2.5.1";

  # Runs through nix-ld: the bundle carries Qt and most xcb libs, but loads GL,
  # fontconfig, PortAudio, wayland and three xcb libs from the host.
  fleasion = pkgs.stdenvNoCC.mkDerivation {
    inherit pname version;
    src = pkgs.fetchurl {
      url = "https://github.com/fleasion/Fleasion/releases/download/v${version}/Fleasion-v${version}-Linux";
      hash = "sha256-u6tCJ6mYTVGnpLspb/Ifboz604atqltJm0PYTZGkrKA=";
    };
    dontUnpack = true;
    installPhase = ''
      runHook preInstall
      install -Dm755 $src $out/bin/fleasion
      runHook postInstall
    '';
    meta = with pkgs.lib; {
      description = "Roblox asset interceptor and replacer";
      homepage = "https://fleasion.github.io/";
      license = licenses.gpl3Only;
      sourceProvenance = with sourceTypes; [binaryNativeCode];
      platforms = ["x86_64-linux"];
      mainProgram = "fleasion";
    };
  };
in {
  # The app's own desktop launcher and restarts run the store binary directly,
  # so a wrapper's LD_LIBRARY_PATH would be skipped; nix-ld covers all paths.
  programs.nix-ld.libraries = with pkgs; [
    portaudio
    libglvnd
    fontconfig
    wayland
    libxcb
    libxcb-wm
    libxcb-keysyms
  ];

  home-manager.users.${config.primaryUser} = {
    home.packages = [fleasion];
  };
}
