# Kari: terminal media browser that opens streams in mpv. Background: docs/user.md
{config, ...}: {
  home-manager.users.${config.primaryUser} = {pkgs, ...}: let
    pname = "kari";
    version = "8.9.6";

    kari = pkgs.stdenvNoCC.mkDerivation {
      inherit pname version;

      src = pkgs.fetchurl {
        url = "https://github.com/Dhairya3391/kari/releases/download/v${version}/kari-linux-amd64";
        hash = "sha256-LHr2aUe0Sd21wtu0ifOE0KNRZEAZsSBKiNbCr3cTfnI=";
      };

      dontUnpack = true;

      # `kari -u` cannot write to the store; update version and hash here.
      installPhase = ''
        runHook preInstall
        install -Dm755 $src $out/bin/kari
        runHook postInstall
      '';

      meta = with pkgs.lib; {
        description = "Terminal media browser and player frontend";
        homepage = "https://github.com/Dhairya3391/kari";
        license = licenses.mit;
        sourceProvenance = with sourceTypes; [binaryNativeCode];
        platforms = ["x86_64-linux"];
        mainProgram = "kari";
      };
    };
  in {
    home.packages = [kari];
  };
}
