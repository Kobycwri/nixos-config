# Atomic Chat: local open-weight LLM chat app (Tauri). There is no nixpkgs
# package, so the pinned x86_64 release AppImage is extracted and wrapped in an
# FHS, like ASSella in modules/gaming/default.nix. The AppImage carries its own
# GTK/WebKit stack, llama.cpp engines and sidecars; models and engine updates
# download into the user's data directory on first use, so only the wrapper is
# declarative here.
#
# An empty `atomic-chat-package-managed` marker next to usr/bin/Atomic-Chat
# turns the built-in self-updater off (upstream's preferred switch: it also
# covers an autostart entry that launches the inner binary directly), so
# Settings says the install is owned by the package manager. Update this
# wrapper by changing version and hash together.
{
  lib,
  pkgs,
  ...
}: let
  pname = "atomic-chat";
  version = "3.0.0";
  src = pkgs.fetchurl {
    url = "https://github.com/AtomicBot-ai/Atomic-Chat/releases/download/v${version}/Atomic.Chat_${version}_amd64.AppImage";
    hash = "sha256-gRP6fCOUzucom0WUHAjB32cyTBQyQjnJCvPS/IO6BEA=";
  };
  appimageContents = pkgs.appimageTools.extract {
    inherit pname version src;
    postExtract = "touch $out/usr/bin/atomic-chat-package-managed";
  };
  desktopItem = pkgs.makeDesktopItem {
    name = "chat.atomic.app";
    desktopName = "Atomic Chat";
    genericName = "Local AI chat";
    comment = "Run open-weight LLMs locally, private, on your machine";
    exec = "atomic-chat %u";
    icon = "chat.atomic.app";
    categories = ["Utility" "Development"];
    keywords = ["AI" "LLM" "chat" "local" "model"];
    mimeTypes = ["x-scheme-handler/atomic-chat"];
    startupNotify = true;
    startupWMClass = "chat.atomic.app";
  };
in {
  home.packages = [
    (pkgs.appimageTools.wrapAppImage {
      inherit pname version;
      contents = appimageContents;
      extraInstallCommands = ''
        install -m 444 -D "${appimageContents}/usr/share/icons/hicolor/32x32/apps/Atomic-Chat.png" \
          "$out/share/icons/hicolor/32x32/apps/chat.atomic.app.png"
        install -m 444 -D "${appimageContents}/usr/share/icons/hicolor/128x128/apps/Atomic-Chat.png" \
          "$out/share/icons/hicolor/128x128/apps/chat.atomic.app.png"
        install -m 444 -D "${appimageContents}/usr/share/icons/hicolor/256x256@2/apps/Atomic-Chat.png" \
          "$out/share/icons/hicolor/256x256/apps/chat.atomic.app.png"
        install -m 444 -D "${desktopItem}/share/applications/chat.atomic.app.desktop" \
          "$out/share/applications/chat.atomic.app.desktop"
      '';
      meta = with lib; {
        description = "Local AI app and inference engine for agents";
        homepage = "https://atomic.chat";
        license = licenses.asl20;
        platforms = ["x86_64-linux"];
        mainProgram = "atomic-chat";
      };
    })
  ];
}
