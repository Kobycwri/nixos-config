# Peripherals: C-Media USB DAC and gaming mouse (host-specific IDs).
# Background: docs/host.md
{pkgs, ...}: {
  # Drop high-resolution wheel events so each detent is one normal event.
  # libinput reads quirks at session start: a rebuild needs a relogin.
  environment.etc."libinput/local-overrides.quirks".text = ''
    [USB GAMING MOUSE wheel]
    MatchBus=usb
    MatchUdevType=mouse
    MatchVendor=0x18F8
    MatchProduct=0x1286
    AttrEventCode=-REL_WHEEL_HI_RES;-REL_HWHEEL_HI_RES;
  '';

  # Restore the hardware level on boot and replug; retry while ALSA creates
  # the controls.
  systemd.services.cmedia-hardware-level = {
    description = "Set the C-Media USB headphone hardware mixer to 44% (-21.3 dB)";
    # Also start on a switch while the card is already plugged.
    wantedBy = ["multi-user.target"];
    after = ["sound.target"];
    serviceConfig = {
      Type = "oneshot";
      # Unplugged DAC is normal; keep it out of `systemctl --failed`.
      SuccessExitStatus = [1];
      ExecStart = pkgs.writeShellScript "cmedia-hardware-level" ''
        tries=10
        while [ "$tries" -gt 0 ]; do
          ${pkgs.alsa-utils}/bin/amixer -c Set sset PCM -- -21.3dB unmute && exit 0
          tries=$((tries - 1))
          ${pkgs.coreutils}/bin/sleep 0.5
        done
        echo "cmedia-hardware-level: no C-Media card after 10 tries" >&2
        exit 1
      '';
    };
  };

  services = {
    pipewire.wireplumber.extraConfig."51-cmedia-soft-mixer" = {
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

    udev.extraRules = ''
      ACTION=="add", SUBSYSTEM=="sound", KERNEL=="card*", ATTRS{idVendor}=="0d8c", ATTRS{idProduct}=="000c", TAG+="systemd", ENV{SYSTEMD_WANTS}+="cmedia-hardware-level.service"
    '';

    # uaccess for this mouse; the generic uinput rule is in
    # modules/gaming/autoclicker.nix.
    udev.packages = [
      (pkgs.writeTextDir "etc/udev/rules.d/70-mouse-uaccess.rules" ''
        # This mouse only (vendor 18f8, product 1286)
        SUBSYSTEM=="input", KERNEL=="event*", ATTRS{idVendor}=="18f8", ATTRS{idProduct}=="1286", TAG+="uaccess"
      '')
    ];
  };
}
