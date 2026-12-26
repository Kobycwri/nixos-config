# Host `nixos` network: hostname, wired link and static address.
# Background: docs/host.md
_: {
  networking.hostName = "nixos";

  # Static address: boot does not wait for networkd-online.
  systemd.network.wait-online.enable = false;

  systemd.network.networks."10-enp34s0" = {
    matchConfig.Name = "enp34s0";
    address = ["192.168.0.136/22"];
    routes = [{Gateway = "192.168.0.1";}];
    networkConfig = {
      # IPv4 resolvers only; add an IPv6 address before adding ULA resolvers.
      DNS = [
        "192.168.0.40"
        "192.168.0.41"
      ];
      IPv6AcceptRA = true;
    };
  };
}
