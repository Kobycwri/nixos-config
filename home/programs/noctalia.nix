# Noctalia: the bar, launcher, control centre, notifications, session lock and
# idle timer. Home Manager ships the module and the package comes from this
# flake's nixpkgs, so no extra input is needed. A systemd user unit starts it
# (and restarts it if it dies), and Hyprland drives it over IPC from
# extra/hyprland.lua.
#
# Ownership note: any `settings` set here make home-manager own
# ~/.config/noctalia/config.toml as an immutable store symlink. The GUI's
# settings menu can still save at runtime, but the next `nixos-rebuild switch`
# replaces the file (moving the edited copy to config.toml.bak, since
# hosts/nixos/home-manager.nix sets backupFileExtension). Declare anything that
# should survive a rebuild here; treat the GUI as read-only for these keys.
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
    };
  };
}
