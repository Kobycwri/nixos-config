# Noctalia: the bar, launcher, control centre, notifications, session lock and
# idle timer. Home Manager ships the module and the package comes from this
# flake's nixpkgs, so no extra input is needed. A systemd user unit starts it
# (and restarts it if it dies), and Hyprland drives it over IPC from
# hyprland.lua.
#
# Ownership note: any `settings` set here make home-manager own
# ~/.config/noctalia/config.toml as an immutable store symlink. The GUI's
# settings menu can still save at runtime, but the next `nixos-rebuild switch`
# replaces the file (and aborts if the GUI left a real file where the symlink
# belongs, rather than backing it up). Declare anything that should survive a
# rebuild here; treat the GUI as read-only for these keys.
{
  programs.noctalia = {
    enable = true;

    # Without this it is a bare child process: if it dies the session loses
    # the bar, the idle timer and the lock screen with no restart.
    systemd.enable = true;

    settings = {
      # The idle timer replaces hypridle's listeners with the same timings:
      # lock after 5 minutes, screens off after 10. `action` stays native
      # (rather than running `hyprctl`, as hypridle did) so Noctalia restores
      # monitor power itself on activity and respects inhibitors, and
      # `pre_action_fade_seconds = 0` keeps the lock immediate as before.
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

        # What hypridle's `before_sleep_cmd` did: lock on logind's
        # PrepareForSleep, so lid close and an explicit suspend both land on
        # the lock screen instead of waking straight into the session.
        lock_before_suspend = true;

        # hyprlock's `grace = 3`: three passwordless seconds after locking.
        grace_period_seconds = 3;
      };

      shell = {
        # No UI transitions or drop shadows: each repaint of a bar, panel,
        # popup or toast costs less, which keeps toasts cheap over games.
        animation = {
          enabled = false;
        };
        popup_shadows = false;
        panel = {
          shadow = false;
        };

        # Readline-style shortcuts (Ctrl+A moves to the start, Ctrl+U deletes
        # to the start) in every Noctalia text field.
        readline_shortcuts = true;

        # Launcher, dock and taskbar apps run as transient systemd user
        # services, so they survive a shell restart and get their own cgroup.
        # Noctalia is already a systemd user unit, so this works without UWSM.
        launch_apps_as_systemd_services = true;

        # Image clipboard previews get an action button that pipes the image
        # into swappy for annotation.
        clipboard_image_action_command = "swappy -f -";
      };

      # Tint application icons in notification toasts and history, and draw
      # the toasts above fullscreen windows (the 5.7.0 default "top" keeps
      # them behind fullscreen apps; upstream 5.8.0 made "overlay" default).
      notification = {
        colorize_icons = true;
        layer = "overlay";
      };

      # Hyprland names each workspace with a Nerd Font glyph in
      # hyprland.lua. Noctalia shows workspace numbers and cuts names to
      # one character by default, so show the glyph names and use the Nerd Font
      # face that carries them instead of the default bar font.
      #
      # Regular style gives the active pill a larger minimum width than the
      # inactive pills (2.2 vs 1.0), so switching workspaces moves the icons by
      # a few pixels. Matching sizes keep every pill the same width.
      # font_scale grows the 11 px mini label; scale grows the pill and its
      # padding so the bigger glyph still fits inside.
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
}
