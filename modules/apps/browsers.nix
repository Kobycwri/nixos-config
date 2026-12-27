# Browsers: LibreWolf (default), Chromium and Tor Browser. Background: docs/user.md
{config, ...}: {
  home-manager.users.${config.primaryUser} = {pkgs, ...}: {
    home.packages = [
      pkgs.librewolf
      # Tor network browser; self-contained bundle.
      pkgs.tor-browser
    ];

    programs.chromium.enable = true;

    # LibreWolf handles links; Chromium stays installed for sites that need it.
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

    # Replace the file apps rewrite instead of failing on a backup collision.
    xdg.configFile."mimeapps.list".force = true;
  };
}
