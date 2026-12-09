# PipeWire/WirePlumber for the session. The extra WirePlumber rule is for the
# USB DAC this machine uses (C-Media), which reports a hardware mixer that does
# not work; `api.alsa.soft-mixer` makes volume control happen in software.
#
# Soft-mixer also means nothing ever writes the hardware mixer, so the card
# stays at the level it powers up with (100%) and the software slider alone
# controls loudness, forcing it far down. `cmedia-hardware-level` puts the
# hardware mixer back to 44% every time the card appears, so it survives both
# boots and replugs.
#
# The level is set in dB rather than percent because the two percentages in
# play disagree. amixer's percentage is linear over the control's dB range,
# while alsamixer (and PipeWire) show the perceptual curve,
# percentage = gain ** (1/3). On this card -16 dB is "44%" to amixer but
# "54%" to alsamixer, and 44% on the scale actually looked at is -21.3 dB
# (which amixer in turn calls 25%).
{pkgs, ...}: {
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

  # Runs when udev sees the card, so a replug is covered as well as a boot. The
  # udev rule fires as soon as the card device exists, which can be before ALSA
  # has created the mixer controls, so a single amixer call sometimes fails and
  # leaves the hardware mixer at 100% until the next replug. Retry with a short
  # delay instead of accepting that first failure.
  systemd.services.cmedia-hardware-level = {
    description = "Set the C-Media USB headphone hardware mixer to 44% (-21.3 dB)";
    # The udev rule below only fires when the card appears, so a switch that
    # introduces or changes this unit while the card is already plugged would
    # leave the hardware mixer alone until the next replug. Being wanted by
    # multi-user.target makes systemd start it on that switch as well as on
    # every boot; the retry loop covers the card not being ready yet.
    wantedBy = ["multi-user.target"];
    after = ["sound.target"];
    serviceConfig = {
      Type = "oneshot";
      # Running out of retries means the card is not plugged in (or its mixer
      # never appeared), which is a normal state for a desktop whose DAC is
      # unplugged. Counting it as success keeps that case out of
      # `systemctl --failed` on every such boot; the script's last line says so
      # in the journal, and the udev rule below starts the unit again when the
      # card appears.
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

  services.udev.extraRules = ''
    ACTION=="add", SUBSYSTEM=="sound", KERNEL=="card*", ATTRS{idVendor}=="0d8c", ATTRS{idProduct}=="000c", TAG+="systemd", ENV{SYSTEMD_WANTS}+="cmedia-hardware-level.service"
  '';
}
