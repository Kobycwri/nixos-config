# PipeWire/WirePlumber for the session; host DAC rules live in hosts/nixos/peripherals.nix.
# Background: docs/desktop.md
{pkgs, ...}: {
  services.pipewire = {
    enable = true;
    alsa = {
      enable = true;
      support32Bit = true;
    };
    pulse.enable = true;

    # 512-sample quantum (~10.7 ms at 48 kHz) for lower game audio latency.
    extraConfig.pipewire."92-low-latency" = {
      "context.properties"."default.clock.quantum" = 512;
    };

    # RNNoise suppression on the default mic (WirePlumber smart filter, mono at
    # 48 kHz); VAD 85-95; raw hardware mics bypass it. Details: docs/desktop.md.
    extraConfig.pipewire."99-mic-denoise" = {
      "context.modules" = [
        {
          name = "libpipewire-module-filter-chain";
          args = {
            "node.description" = "Noise Canceling Microphone";
            "media.name" = "Noise Canceling Microphone";
            "filter.graph" = {
              nodes = [
                {
                  type = "ladspa";
                  name = "rnnoise";
                  plugin = "${pkgs.rnnoise-plugin}/lib/ladspa/librnnoise_ladspa.so";
                  label = "noise_suppressor_mono";
                  control = {
                    "VAD Threshold (%)" = 85.0;
                    "VAD Grace Period (ms)" = 200;
                    "Retroactive VAD Grace (ms)" = 0;
                  };
                }
              ];
            };
            "audio.rate" = 48000;
            "audio.channels" = 1;
            "audio.position" = ["MONO"];
            "capture.props" = {
              "node.name" = "capture.rnnoise_source";
              "node.passive" = true;
              "media.role" = "DSP";
              "audio.rate" = 48000;
            };
            "playback.props" = {
              "node.name" = "rnnoise_source";
              "node.description" = "Noise Canceling Microphone";
              "media.class" = "Audio/Source";
              "audio.rate" = 48000;
              "filter.smart" = true;
              "filter.smart.name" = "rnnoise-mic";
            };
          };
        }
      ];
    };
  };

  security.rtkit.enable = true;
}
