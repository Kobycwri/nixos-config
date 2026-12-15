# Stack-wide networking behaviour. Addresses, interface names and DNS servers
# are host-specific and live in hosts/<host>/network.nix.
_: {
  networking = {
    # Addresses are declared per link in hosts/<host>/network.nix. Leaving
    # useDHCP at its default generates 99-*-dhcp.network units that also match
    # enp34s0 and only lose to 10-enp34s0.network by file-name order.
    useDHCP = false;
    # networkd is the manager, not the scripted dhcpcd path: hosts/*/network.nix
    # declares its link as a systemd.network unit.
    useNetworkd = true;
    # "enabled" rather than the default "default": this host always uses
    # privacy addresses.
    tempAddresses = "enabled";
  };

  services.resolved.enable = true;

  systemd.network.enable = true;

  # Cloudflare WARP: an on-demand, system-wide tunnel. The daemon starts at
  # boot but stays disconnected, so nothing changes until `warp-cli connect`;
  # `warp-cli disconnect` restores the direct path. tunnel_only routes every
  # port and protocol while leaving DNS to resolved: that keeps the host
  # resolvers working and avoids WARP's systemd version detection bug on NixOS
  # (it rewrites /etc/resolv.conf, which resolved owns). The client only makes
  # outbound connections, so no inbound UDP port is opened.
  services.cloudflare-warp = {
    enable = true;
    openFirewall = false;
  };
}
