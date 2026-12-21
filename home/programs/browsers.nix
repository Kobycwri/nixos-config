# Browsers: LibreWolf for normal use, Chromium installed alongside it for the
# sites that need a Chromium engine. The MIME defaults below make LibreWolf
# open links from other applications and send directories to Luciole.
_: {
  programs.chromium = {
    enable = true;
  };

  # LibreWolf handles web content and links by default; Chromium stays
  # installed for the sites that need it, selectable from the browser itself.
  xdg.mimeApps = {
    enable = true;
    defaultApplications = let
      browser = "librewolf.desktop";
    in {
      "application/xhtml+xml" = browser;
      "text/html" = browser;
      "x-scheme-handler/http" = browser;
      "x-scheme-handler/https" = browser;
      "x-scheme-handler/about" = browser;
      "x-scheme-handler/unknown" = browser;
      # Both Nightcap editions advertise these handlers; declare the Mac
      # client here so a fresh profile does not depend on whichever one the
      # mutable ~/.config/mimeapps.list happened to pick. The Android entry
      # stays reachable from the app menu.
      "x-scheme-handler/roblox" = "io.github.CoderDayton.nightcap-mac.desktop";
      "x-scheme-handler/roblox-player" = "io.github.CoderDayton.nightcap-mac.desktop";
      # Folders (faugus's "Open game location") open in Luciole; the desktop
      # entry comes from the luciole package. Yazi's foot-window handler
      # (home/programs/default.nix) stays as an explicit fallback.
      "inode/directory" = "dev.noctalia.luciole.desktop";
    };
  };

  # Apps rewrite ~/.config/mimeapps.list, so a switch can find a real file
  # where the generated one belongs. Replace it instead of stopping activation
  # on a *.backup collision (a second rewrite would otherwise fail).
  xdg.configFile."mimeapps.list".force = true;
}
