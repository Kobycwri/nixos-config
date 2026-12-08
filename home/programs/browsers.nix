{...}: {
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
    };
  };
}
