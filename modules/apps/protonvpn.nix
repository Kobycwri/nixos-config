# Proton VPN as a wg-quick tunnel from a config outside the store.
# Background: docs/user.md
_: {
  networking.wg-quick.interfaces.proton = {
    # The downloaded config holds the private key, so it stays in /etc.
    configFile = "/etc/wireguard/proton.conf";
    # The file is added after the first switch; do not fail boot without it.
    autostart = false;
  };
}
