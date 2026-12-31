# Non-Steam game launchers: Prism, Heroic, faugus-launcher, Quadra, both
# Nightcap clients, Roblox Launcher and osu!lazer; imports the shared
# Proton/game runtime base.
# Background: docs/gaming.md
{
  config,
  pkgs,
  lib,
  inputs,
  localBuild,
  ...
}: let
  system = pkgs.stdenv.hostPlatform.system;

  nightcap = inputs.nightcap.packages.${system}.default;
  mocktail = localBuild pkgs inputs.nightcap-android.packages.${system}.default;
  robloxLauncher = inputs.roblox-launcher.packages.${system}.default;

  # Nightcap's WebKitGTK helper can leave its web processes behind after it
  # exits (WebKit bug 333249). Run the real helper under a marker variable and
  # kill everything that inherited it once the helper exits. Details:
  # docs/gaming.md.
  webviewHelper = {
    name,
    relatives,
  }:
    pkgs.writeShellScriptBin name ''
      exe="$(${pkgs.coreutils}/bin/readlink "/proc/$PPID/exe")" || exit 1
      dir="''${exe%/*}"
      helper=
      for relative in ${lib.escapeShellArgs relatives}; do
        if [ -x "$dir/$relative" ]; then
          helper="$dir/$relative"
          break
        fi
      done
      if [ -z "$helper" ]; then
        echo "${name}: no webview helper next to $exe" >&2
        exit 1
      fi

      marker="nightcap-webview-$$-$RANDOM$RANDOM"
      cleanup() {
        local entry pid pair
        for entry in /proc/[0-9]*/environ; do
          pid="''${entry#/proc/}"
          pid="''${pid%/environ}"
          while IFS= read -r -d "" pair; do
            if [ "$pair" = "NIGHTCAP_WEBVIEW_MARKER=$marker" ]; then
              kill -KILL "$pid" 2>/dev/null
              break
            fi
          done 2>/dev/null <"$entry"
        done
      }
      trap cleanup EXIT
      # Nightcap sends SIGTERM if the helper ignores its close request.
      trap 'if [ -n "''${child:-}" ]; then kill -TERM "$child" 2>/dev/null; fi' TERM INT HUP

      NIGHTCAP_WEBVIEW_MARKER="$marker" "$helper" "$@" <&0 &
      child=$!
      status=0
      while :; do
        wait "$child"
        status=$?
        kill -0 "$child" 2>/dev/null || break
      done
      exit "$status"
    '';

  nightcapHelper = webviewHelper {
    name = "nightcap-webview-helper";
    relatives = ["nightcap_webview_helper"];
  };
  mocktailHelper = webviewHelper {
    name = "mocktail-webview-helper";
    relatives = ["mocktail_webview_helper" "../lib/mocktail/mocktail_webview_helper"];
  };

  # The apps look up the helper next to their own executable or from these
  # variables, so each client gets a wrapper that exports the path.
  nightcapCli = pkgs.writeShellScriptBin "nightcap" ''
    export NIGHTCAP_WEBVIEW_HELPER=${nightcapHelper}/bin/nightcap-webview-helper
    exec ${nightcap}/bin/nightcap "$@"
  '';
  nightcapApp = pkgs.symlinkJoin {
    name = "nightcap-mac-webview-cleanup";
    paths = [nightcap];
    postBuild = ''
      rm "$out/bin/nightcap"
      install -m755 ${nightcapCli}/bin/nightcap "$out/bin/nightcap"
      # Fuzzel shows only Name; tell the two Nightcap clients apart.
      desktop="$out/share/applications/io.github.CoderDayton.nightcap-mac.desktop"
      rm "$desktop"
      sed 's/^Name=Nightcap$/Name=Nightcap (Mac)/' \
        ${nightcap}/share/applications/io.github.CoderDayton.nightcap-mac.desktop >"$desktop"
    '';
  };

  mocktailCli = pkgs.writeShellScriptBin "mocktail" ''
    export MOCKTAIL_WEBVIEW_HELPER=${mocktailHelper}/bin/mocktail-webview-helper
    exec ${mocktail}/bin/mocktail "$@"
  '';
  mocktailApp = pkgs.symlinkJoin {
    name = "nightcap-android-webview-cleanup";
    paths = [mocktail];
    postBuild = ''
      rm "$out/bin/mocktail"
      install -m755 ${mocktailCli}/bin/mocktail "$out/bin/mocktail"
      # mocktail's desktop entry stores the package path; point it at this
      # wrapper and give it a name Fuzzel can tell apart from the Mac client.
      desktop="$out/share/applications/io.github.CoderDayton.nightcap.desktop"
      rm "$desktop"
      sed -e "s|${mocktail}|$out|g" \
        -e 's/^Name=Nightcap$/Name=Nightcap (Android)/' \
        ${mocktail}/share/applications/io.github.CoderDayton.nightcap.desktop >"$desktop"
    '';
  };
in {
  imports = [./base.nix];

  environment.systemPackages = with pkgs; [
    prismlauncher
    heroic
    faugus-launcher
    # No Wine here: Proton is the only way Windows games run.
    (localBuild pkgs inputs.quadra.packages.${system}.quadra)
    # Both Nightcap editions: the Mac client and the Android one (`mocktail`).
    nightcapApp
    mocktailApp
    # Release AppImage: it has score submission and multiplayer.
    osu-lazer-bin
  ];

  home-manager.users.${config.primaryUser} = _: {
    # Native Roblox game browser that starts games in Nightcap.
    # Background: docs/gaming.md.
    home.packages = [robloxLauncher];

    xdg.mimeApps = {
      enable = true;
      defaultApplications = {
        # Declare the Mac Nightcap handler; the Android entry stays in the menu.
        "x-scheme-handler/roblox" = "io.github.CoderDayton.nightcap-mac.desktop";
        "x-scheme-handler/roblox-player" = "io.github.CoderDayton.nightcap-mac.desktop";
      };
    };
  };
}
