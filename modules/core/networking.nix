# Stack-wide networking policy; addresses live in hosts/nixos/network.nix.
# Background: docs/core.md
_: {
  networking = {
    # Addresses are declared per link; default DHCP units would also match
    # enp34s0 and lose only by file-name order.
    useDHCP = false;
    # networkd is the manager; the host declares its link as a unit.
    useNetworkd = true;
    # Always use IPv6 privacy addresses.
    tempAddresses = "enabled";
    # nftables firewall backend; nothing here needs iptables.
    nftables.enable = true;
  };

  services.resolved.enable = true;
}
