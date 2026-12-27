# Proton VPN as a wg-quick tunnel from a config outside the store.
# Profiles live in /etc/wireguard/protonvpn; protonvpn.sh selects one.
# Background: docs/user.md
{config, ...}: {
  networking.wg-quick.interfaces.proton = {
    # The downloaded config holds the private key, so it stays in /etc.
    configFile = "/etc/wireguard/proton.conf";
    # The file is added after the first switch; do not fail boot without it.
    autostart = false;
  };

  home-manager.users.${config.primaryUser} = {config, ...}: {
    home.file.".scripts/protonvpn.sh".source = ./scripts/protonvpn.sh;

    # App launcher entry: opens Noctalia's dmenu picker (protonvpn.sh switch).
    xdg.desktopEntries.protonvpn = {
      name = "Proton VPN";
      comment = "Choose a Proton VPN profile and connect";
      exec = "${config.home.homeDirectory}/.scripts/protonvpn.sh switch";
      icon = "network-vpn";
      terminal = false;
      categories = ["Network"];
      settings.Keywords = "vpn;proton;wireguard;tunnel;switch;connect;disconnect;";
    };

    # `/vpn` provider: lists the profiles; choosing one connects to it.
    programs.noctalia.settings.shell.launcher.dmenu.entry.vpn = {
      label = "Proton VPN";
      command = "${config.home.homeDirectory}/.scripts/protonvpn.sh list";
      exec = "${config.home.homeDirectory}/.scripts/protonvpn.sh connect {selection}";
      prefix = "vpn";
      glyph = "shield";
    };
  };
}
