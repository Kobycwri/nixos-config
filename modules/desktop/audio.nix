# PipeWire/WirePlumber for the session. Hardware-specific rules, such as the
# C-Media USB DAC's soft mixer and hardware level, live in the host directory
# (hosts/nixos/peripherals.nix), so this module stays valid on another machine.
_: {
  services.pipewire = {
    enable = true;
    alsa = {
      enable = true;
      support32Bit = true;
    };
    pulse.enable = true;

    # Lower the server quantum from PipeWire's default 1024 to 512 samples
    # (~10.7 ms at 48 kHz instead of ~21.3 ms), for lower game audio latency.
    extraConfig.pipewire."92-low-latency" = {
      "context.properties"."default.clock.quantum" = 512;
    };
  };

  security.rtkit.enable = true;
}
