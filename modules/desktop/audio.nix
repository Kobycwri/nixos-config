# PipeWire/WirePlumber for the session. Hardware-specific rules, such as the
# C-Media USB DAC's soft mixer and hardware level, live in the host directory
# (hosts/nixos/peripherals.nix), so this module stays valid on another machine.
_: {
  services = {
    pulseaudio.enable = false;

    pipewire = {
      enable = true;
      alsa = {
        enable = true;
        support32Bit = true;
      };
      pulse.enable = true;
      # jack.enable = true;
    };
  };

  security.rtkit.enable = true;
}
