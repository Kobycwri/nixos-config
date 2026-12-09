# Networking for host `nixos`: hostname, the wired link and its static address.
# The stack-wide settings live in modules/core/networking.nix; everything that
# names a device or an address belongs here so cloning this host onto other
# hardware means copying one file.
_: {
  networking.hostName = "nixos";

  systemd.network.networks."10-enp34s0" = {
    matchConfig.Name = "enp34s0";
    address = ["192.168.0.136/22"];
    routes = [{Gateway = "192.168.0.1";}];
    networkConfig = {
      # IPv4 only: this host has no IPv6 address (the interface only gets a
      # link-local one, and the router advertises no prefix), so the ULA
      # resolvers fdf9:6341:caa2::40/41 are unreachable and would only add
      # failed lookups. Add an address on that prefix here before adding
      # them back to DNS.
      DNS = [
        "192.168.0.40"
        "192.168.0.41"
      ];
      IPv6AcceptRA = true;
    };
  };
}
