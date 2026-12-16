# Networking for host `nixos`: hostname, the wired link and its static address.
# The stack-wide settings live in modules/core/networking.nix; everything that
# names a device or an address belongs here so cloning this host onto other
# hardware means copying one file.
_: {
  networking.hostName = "nixos";

  # The address is static and IPv6 comes from router advertisements, so boot
  # does not need systemd-networkd-wait-online.
  systemd.network.wait-online.enable = false;

  systemd.network.networks."10-enp34s0" = {
    matchConfig.Name = "enp34s0";
    address = ["192.168.0.136/22"];
    routes = [{Gateway = "192.168.0.1";}];
    networkConfig = {
      # IPv4 resolvers only, although IPv6 is enabled (IPv6AcceptRA below):
      # the host has no static IPv6 address, so the ULA resolvers
      # fdf9:6341:caa2::40/41 that used to be listed here are not reachable and
      # would only add failed lookups. Add an address on that prefix before
      # adding them back to DNS.
      DNS = [
        "192.168.0.40"
        "192.168.0.41"
      ];
      # IPv6 is on: the interface picks up RA and gets a link-local address.
      IPv6AcceptRA = true;
    };
  };
}
