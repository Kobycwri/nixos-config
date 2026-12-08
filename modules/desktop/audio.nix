# PipeWire/WirePlumber for the session. The extra WirePlumber rule is for the
# USB DAC this machine uses (C-Media), which reports a hardware mixer that does
# not work; `api.alsa.soft-mixer` makes volume control happen in software.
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

      wireplumber.extraConfig."51-cmedia-soft-mixer" = {
        "monitor.alsa.rules" = [
          {
            matches = [
              {"device.name" = "~alsa_card.usb-0d8c_C-Media.*";}
              {"device.vendor.id" = "usb:0d8c";}
              {"device.product.id" = "0x000c";}
            ];
            actions = {
              update-props = {
                "api.alsa.soft-mixer" = true;
              };
            };
          }
        ];
      };
    };
  };

  security.rtkit.enable = true;
}
