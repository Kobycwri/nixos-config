# Roblox Launcher: native GTK app that browses Roblox games, signs in with a
# browser cookie, shows friends, servers and recommendations, and plays games
# in Nightcap.
# Background: docs/gaming.md.
{
  lib,
  python3Packages,
  wrapGAppsHook4,
  gobject-introspection,
  gtk4,
  libadwaita,
}:
python3Packages.buildPythonApplication {
  pname = "roblox-launcher";
  version = "0.8.0";
  format = "other";

  src = ./.;

  nativeBuildInputs = [
    wrapGAppsHook4
    gobject-introspection
  ];

  buildInputs = [
    gtk4
    libadwaita
  ];

  dependencies = [python3Packages.pygobject3];

  doCheck = false;
  # The app is plain scripts, not a Python distribution with metadata.
  dontCheckPythonMetadata = true;

  installPhase = ''
    runHook preInstall
    install -Dm755 roblox_launcher.py $out/bin/roblox-launcher
    install -Dm644 roblox_api.py $out/bin/roblox_api.py
    install -Dm644 dev.local.RobloxLauncher.desktop $out/share/applications/dev.local.RobloxLauncher.desktop
    runHook postInstall
  '';

  meta = with lib; {
    description = "Native Roblox game browser and launcher for Nightcap";
    mainProgram = "roblox-launcher";
    platforms = platforms.linux;
  };
}
