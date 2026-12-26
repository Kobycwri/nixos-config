# Steam client, SLSsteam, ASSella and the ACCELA data fixes. Imports the shared
# Proton/game runtime base. Background: docs/gaming.md
{
  config,
  lib,
  pkgs,
  inputs,
  localBuild,
  ...
}: let
  system = pkgs.stdenv.hostPlatform.system;

  # SLSsteam hooks the Steam client through LD_AUDIT. It compiles locally, so
  # it opts in to mold and the build tcache; upstream's Makefile hardcodes g++,
  # so the linker flag is unused. The patch keeps SLSsteam and its plugins
  # quiet.
  slsSteam = localBuild pkgs (inputs.sls-steam.packages.${system}.sls-steam.overrideAttrs (old: {
    patches = (old.patches or []) ++ [./sls-steam-no-notifications.patch];
  }));

  # ASSella (ACCELA fork) has no package upstream: fetch its pinned release
  # AppImage and wrap it with the libraries Qt needs from outside.
  assella = let
    pname = "assella";
    version = "3.2.1";
    src = pkgs.fetchurl {
      url = "https://github.com/niwia/ASSella/releases/download/v${version}/ASSella.AppImage";
      hash = "sha256-4PcIR72i6c7cuK20U6UcQVtCXaSLU9giYz8eoDvtl3I=";
    };
    appimageContents = pkgs.appimageTools.extract {inherit pname version src;};
  in
    pkgs.appimageTools.wrapType2 {
      inherit pname version src;
      extraPkgs = p:
        with p; [
          xcb-util-cursor
          zstd
        ];
      extraInstallCommands = ''
        install -m 444 -D "${appimageContents}/assella.png" "$out/share/icons/hicolor/256x256/apps/assella.png"
        install -m 444 -D "${appimageContents}/assella.svg" "$out/share/icons/hicolor/scalable/apps/assella.svg"
        install -m 444 -D "${appimageContents}/assella.desktop" "$out/share/applications/assella.desktop"
        substituteInPlace "$out/share/applications/assella.desktop" \
          --replace-fail 'Exec=AppRun %U' 'Exec=assella %U'
      '';
      meta = with lib; {
        description = "Steam game and depot management suite (fork of ACCELA)";
        homepage = "https://github.com/niwia/ASSella";
        license = licenses.gpl3Only;
        platforms = ["x86_64-linux"];
        mainProgram = "assella";
      };
    };

  # ASSella's Netsock launch option loads this library. Build it from the
  # pinned source so the path Headcrab installs to exists on every switch.
  netsock = localBuild pkgs (pkgs.runCommand "steamnetsock-patch" {
      nativeBuildInputs = [pkgs.gcc];
      src = pkgs.fetchFromGitHub {
        owner = "yesyes0649";
        repo = "steamnetsock-patch";
        rev = "debc68203bee5bad0f8740a7aefa0e988b951d8d";
        hash = "sha256-77jQSgMaalItdf50dT1ASTmRUae+K/2D99ASd8Lgwg0=";
      };
    } ''
      mkdir -p $out/lib
      gcc -O3 -shared -fPIC $NIX_CFLAGS_LINK -o $out/lib/netsock.so $src/steamclient_audit.c -ldl
    '');
in {
  imports = [./base.nix];

  environment.systemPackages = [assella];

  programs.steam = {
    enable = true;
    package = pkgs.steam.override {
      extraEnv.LD_AUDIT = "${slsSteam}/SLSsteam.so";
    };
    # Steam's FHS cannot see the home profile's cursor theme.
    extraPackages = lib.mkAfter (
      lib.optional (config.stylix.enable or false) config.stylix.cursor.package
    );
  };

  home-manager.users.${config.primaryUser} = {
    config,
    lib,
    pkgs,
    ...
  }: {
    home = {
      file = {
        # ASSella only detects SLSsteam by this path.
        ".local/share/SLSsteam/SLSsteam.so".source = "${slsSteam}/SLSsteam.so";
      };

      activation = {
        install-netsock = lib.hm.dag.entryAfter ["writeBoundary"] ''
          ${pkgs.coreutils}/bin/install -Dm644 ${netsock}/lib/netsock.so \
            "${config.xdg.configHome}/SLSsteam/tools/netsock/netsock.so"
        '';

        # ACCELA shipped steam_headers.db read-only; make the user's copies
        # writable so ASSella's cache writes do not fail.
        fix-accela-db-permissions = lib.hm.dag.entryAfter ["writeBoundary"] ''
          accelaData="${config.xdg.dataHome}/ACCELA"
          for dbFile in "$accelaData/steam_headers.db" "$accelaData/db/steam_headers.db"; do
            if [ -e "$dbFile" ]; then
              ${pkgs.coreutils}/bin/chmod u+rw "$dbFile"
            fi
          done
          if [ -d "$accelaData/db" ]; then
            ${pkgs.coreutils}/bin/chmod u+rwx "$accelaData/db"
          fi
        '';
      };
    };
  };
}
