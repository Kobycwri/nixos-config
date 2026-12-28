# Desktop session tools: terminal, file manager, Wayland helpers, screenshots,
# game screen recorder and media keys. Hyprland's config uses these.
# Background: docs/desktop.md
{config, ...}: {
  # Game replay buffer recorder (gsr-toggle.sh / gsr-clip.sh).
  programs.gpu-screen-recorder.enable = true;

  home-manager.users.${config.primaryUser} = {pkgs, ...}: {
    home.packages = with pkgs; [
      swappy
      luciole
      libnotify
      wl-clipboard
      grim
      grimblast
      slurp
      wayfreeze
      # Encode the region screenshot after wayfreeze exits.
      netpbm
      # Needed by Hyprland's Lua config (Xresources and X11 root cursor).
      xrdb
      xsetroot
      wiremix
      wl-gammarelay-rs
      rayburst
    ];

    home.file = {
      ".scripts/gammarelay.sh".source = ./scripts/gammarelay.sh;
      ".scripts/gsr-clip.sh".source = ./scripts/gsr-clip.sh;
      ".scripts/gsr-common.sh".source = ./scripts/gsr-common.sh;
      ".scripts/gsr-toggle.sh".source = ./scripts/gsr-toggle.sh;
      ".scripts/player-shift.sh".source = ./scripts/player-shift.sh;
      ".scripts/screenshot-common.sh".source = ./scripts/screenshot-common.sh;
      ".scripts/screenshot-full.sh".source = ./scripts/screenshot-full.sh;
      ".scripts/screenshot-region-body.sh".source = ./scripts/screenshot-region-body.sh;
      ".scripts/screenshot-region.sh".source = ./scripts/screenshot-region.sh;
      ".scripts/screenshot-window.sh".source = ./scripts/screenshot-window.sh;
    };

    programs = {
      foot = {
        enable = true;
        # Server: footclient windows share fonts and glyph cache.
        server.enable = true;
        # Roomier padding, scrollback and hidden pointer; stylix sets colours/font.
        settings = {
          main.pad = "10x10 center-when-maximized-and-fullscreen";
          scrollback.lines = 10000;
          mouse.hide-when-typing = "yes";
        };
      };
      # Kept for terminal work; luciole is the default GUI file manager.
      yazi = {
        enable = true;
        enableNushellIntegration = true;
        # Yazi's built-in archive previewer finds 7zz from systemPackages.
      };
      mpv.enable = true;
    };

    # Keep MPRIS resident so media keys target the last-active player;
    # playerctl can crash, so restart on failure.
    services.playerctld.enable = true;
    systemd.user.services.playerctld.Service = {
      Restart = "on-failure";
      RestartSec = "2s";
    };

    xdg = {
      # Folders open in Luciole; Yazi's foot-window handler stays as a fallback.
      mimeApps = {
        enable = true;
        defaultApplications."inode/directory" = "dev.noctalia.luciole.desktop";
      };
      # Replace a pre-existing file instead of failing activation.
      configFile."mimeapps.list".force = true;

      desktopEntries = {
        # Open Yazi in a foot window (fallback; Luciole is the default for folders).
        "yazi-directory" = {
          name = "Yazi (directory)";
          comment = "Open a directory in Yazi";
          exec = "footclient -e yazi %f";
          terminal = false;
          noDisplay = true;
          mimeType = ["inode/directory"];
        };
      };
    };
  };
}
