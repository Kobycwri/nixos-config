# Stack-wide networking behaviour. Addresses, interface names and DNS servers
# are host-specific and live in hosts/<host>/network.nix.
_: {
  networking = {
    networkmanager.enable = false;
    useNetworkd = true;
    useDHCP = false;
    tempAddresses = "enabled";
  };

  services.resolved.enable = true;

  systemd.network.enable = true;
}
