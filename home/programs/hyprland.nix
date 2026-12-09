# Hyprland's user side. `configType = "lua"` hands extra/hyprland.lua to
# Hyprland as its whole config (read as an opaque string, so the `lua` check in
# flake.nix exists to catch syntax errors), which is where keybinds and window
# rules live. `package`/`portalPackage` are null so the system's copy from
# modules/desktop/hyprland.nix is used instead of a second one in the profile.
#
# Locking and idling are Noctalia's (home/programs/noctalia.nix): it owns the
# idle timer and the lock surface and locks on logind's PrepareForSleep, so
# there is no separate hypridle/hyprlock pair to keep in step with it.
_: {
  # Home-manager defaults to graphical-session.target. Hyprland creates
  # hyprland-session.target, and the user units below (Noctalia) need to start
  # after the compositor is actually up, not just after login.
  wayland.systemd.target = "hyprland-session.target";

  wayland.windowManager.hyprland = {
    enable = true;
    package = null;
    portalPackage = null;
    configType = "lua";

    extraConfig = builtins.readFile ./extra/hyprland.lua;
  };
}
