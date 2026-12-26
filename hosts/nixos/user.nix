# The host user: `primaryUser` is the login name every feature module attaches
# its home-manager settings to; the rest is personal to this user on this host.
# Background: docs/user.md
{config, ...}: {
  primaryUser = "main";

  home-manager.users.${config.primaryUser} = {config, ...}: {
    # Last.fm scrobble account (username is public; the password file stays
    # outside the store, set by the music module).
    services.mpdscribble.endpoints."last.fm".username = "Kobycwri";

    # Host-specific wired-address toggle: script and launcher entry.
    home.file.".scripts/ip-toggle.sh".source = ./scripts/ip-toggle.sh;

    xdg.desktopEntries.ip-toggle = {
      name = "Toggle Wired IP";
      comment = "Switch enp34s0 between 192.168.0.136 and 192.168.0.201";
      exec = "${config.home.homeDirectory}/.scripts/ip-toggle.sh";
      icon = "network-wired";
      terminal = false;
      categories = ["Network"];
      settings.Keywords = "ip;address;network;toggle;136;201;";
    };
  };
}
