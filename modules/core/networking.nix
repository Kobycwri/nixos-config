# Stack-wide networking behaviour. Addresses, interface names and DNS servers
# are host-specific and live in hosts/<host>/network.nix.
_: {
  networking = {
    networkmanager.enable = false;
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
