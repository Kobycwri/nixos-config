# Noctalia: bar, launcher, notifications, lock screen and idle timer.
# Settings here make home-manager own config.toml; edit keys here, not in the
# GUI (a switch overwrites them). Background: docs/desktop.md
{config, ...}: {
  home-manager.users.${config.primaryUser} = _: {
    programs.noctalia = {
      enable = true;

      # Restart it if it dies; it owns the bar, idle timer and lock screen.
      systemd.enable = true;

      settings = {
        # Lock after 5 min, screens off after 10; native actions respect inhibitors.
        idle = {
          pre_action_fade_seconds = 0.0;

          behavior = {
            lock = {
              enabled = true;
              timeout = 300;
              action = "lock";
            };

            "screen-off" = {
              enabled = true;
              timeout = 600;
              action = "screen_off";
            };
          };
        };

        lockscreen = {
          enabled = true;

          # Lock on suspend (lid close or explicit) instead of waking into the session.
          lock_before_suspend = true;

          # Three passwordless seconds after locking (hyprlock's grace = 3).
          grace_period_seconds = 3;
        };

        shell = {
          # No transitions or shadows: fewer repaints, cheaper toasts over games.
          animation = {
            enabled = false;
          };
          popup_shadows = false;
          panel = {
            shadow = false;
          };

          # Readline-style shortcuts (Ctrl+A, Ctrl+U) in every text field.
          readline_shortcuts = true;

          # Apps get their own systemd scope and survive a shell restart.
          launch_apps_as_systemd_services = true;

          # Clipboard image action button opens swappy.
          clipboard_image_action_command = "swappy -f -";
        };

        # Tint icons; draw toasts above fullscreen windows.
        notification = {
          colorize_icons = true;
          layer = "overlay";
        };

        # Show Hyprland's glyph names in a Nerd Font; equal pill sizes keep the
        # icons from shifting. Details: docs/desktop.md.
        widget.workspaces = {
          label_source = "name";
          max_label_chars = 6;
          font_family = "JetBrainsMono Nerd Font Mono";
          font_scale = 1.5;
          scale = 1.45;
          active_pill_size = 1.0;
          inactive_pill_size = 1.0;
        };
      };
    };
  };
}
