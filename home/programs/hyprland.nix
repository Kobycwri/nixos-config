# Hyprland's user side. `configType = "lua"` hands extra/hyprland.lua to
# Hyprland as its whole config (read as an opaque string, so the `lua` check in
# flake.nix exists to catch syntax errors), which is where keybinds and window
# rules live. `package`/`portalPackage` are null so the system's copy from
# modules/desktop/hyprland.nix is used instead of a second one in the profile.
#
# The lock and idle configs live here too. modules/desktop/hyprland.nix installs
# hyprlock/hypridle and the PAM service; hypridle is started from
# extra/hyprland.lua because there is no display manager to start
# graphical-session.target for it.
_: {
  wayland.windowManager.hyprland = {
    enable = true;
    package = null;
    portalPackage = null;
    configType = "lua";

    extraConfig = builtins.readFile ./extra/hyprland.lua;
  };

  # `package = null` keeps the profile from installing a second hyprlock; the
  # system copy is the one that matches the PAM service.
  programs.hyprlock = {
    enable = true;
    package = null;
    settings = {
      general = {
        hide_cursor = true;
        grace = 3;
      };

      # The background colour is left to stylix's hyprlock target, which owns
      # the `background` option; a list here would clash with its definition.
      label = [
        {
          monitor = "";
          text = "$TIME";
          font_family = "JetBrainsMono Nerd Font Mono";
          font_size = 96;
          color = "rgba(224, 222, 244, 1.0)";
          position = "0, 140";
          halign = "center";
          valign = "center";
        }
        {
          monitor = "";
          text = "Locked";
          font_family = "JetBrainsMono Nerd Font Mono";
          font_size = 18;
          color = "rgba(224, 222, 244, 0.7)";
          position = "0, 60";
          halign = "center";
          valign = "center";
        }
      ];

      # An attrset, not a one-element list, so these keys merge with the
      # colours stylix's hyprlock target defines for the same block.
      input-field = {
        monitor = "";
        size = "320, 50";
        outline_thickness = 2;
        dots_size = 0.25;
        dots_spacing = 0.3;
        dots_center = true;
        fade_on_empty = false;
        placeholder_text = "Password…";
        position = "0, -140";
        halign = "center";
        valign = "center";
      };
    };
  };

  xdg.configFile."hypr/hypridle.conf".text = ''
    general {
        lock_cmd = pidof hyprlock || hyprlock
        before_sleep_cmd = pidof hyprlock || hyprlock
        after_sleep_cmd = hyprctl dispatch dpms on
    }

    listener {
        timeout = 300
        on-timeout = pidof hyprlock || hyprlock
    }

    listener {
        timeout = 600
        on-timeout = hyprctl dispatch dpms off
        on-resume = hyprctl dispatch dpms on
    }
  '';
}
