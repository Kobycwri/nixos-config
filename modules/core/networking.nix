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
}
