# Stack-wide networking behaviour. Addresses, interface names and DNS servers
# are host-specific and live in hosts/<host>/network.nix.
{...}: {
  networking.networkmanager.enable = false;
  networking.useNetworkd = true;
  networking.useDHCP = false;
  networking.tempAddresses = "enabled";

  services.resolved.enable = true;

  systemd.network.enable = true;
}
