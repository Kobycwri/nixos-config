# PipeWire/WirePlumber for the session. Hardware-specific rules, such as the
# C-Media USB DAC's soft mixer and hardware level, live in the host directory
# (hosts/nixos/peripherals.nix), so this module stays valid on another machine.
{pkgs, ...}: {
  services.pipewire = {
    enable = true;
    alsa = {
      enable = true;
      support32Bit = true;
    };
    pulse.enable = true;

    # 1024 samples (~21.3 ms at 48 kHz) is PipeWire's default and keeps audio
    # wakeups low. A game that needs lower latency can request it per process
    # (for example PIPEWIRE_LATENCY=512/48000 in its launch options).
    extraConfig.pipewire."92-quantum" = {
      "context.properties"."default.clock.quantum" = 1024;
    };

    # RNNoise (Xiph's noise suppressor) runs as a WirePlumber smart filter
    # between apps that record from the default microphone and the hardware
    # source, so the default input stays the physical mic. The default-target
    # filter follows whichever mic is default. The graph is mono (stereo mics
    # are downmixed) and needs the 48 kHz rate (PipeWire's default). A higher
    # VAD threshold mutes more noise but can cut quiet speech; the plugin author
    # suggests 85-95. Apps that explicitly select a raw hardware mic bypass it.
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
