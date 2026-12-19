# Hyprland's user side. `configType = "lua"` hands hyprland.lua to
# Hyprland as its whole config (read as an opaque string, so the `lua` check in
# flake.nix exists to catch syntax errors), which is where keybinds and window
# rules live. `package`/`portalPackage` are null so the system's copy from
# modules/desktop/hyprland.nix is used instead of a second one in the profile.
#
# Locking and idling are Noctalia's (home/programs/noctalia.nix): it owns the
# idle timer and the lock surface and locks on logind's PrepareForSleep, so
# there is no separate hypridle/hyprlock pair to keep in step with it.
{config, ...}: {
  # Home-manager defaults to graphical-session.target. Hyprland creates
  # hyprland-session.target, and the user units below (Noctalia) need to start
  # after the compositor is actually up, not just after login.
  wayland.systemd.target = "hyprland-session.target";

  wayland.windowManager.hyprland = {
    enable = true;
    package = null;
    portalPackage = null;
    configType = "lua";

    # The compositor's GDK_SCALE (hyprland.lua section 2a) and
    # PROTON_ENABLE_WAYLAND (modules/gaming/default.nix) only reach apps
    # Hyprland spawns directly. Noctalia launches apps as systemd user
    # services, which see only variables imported at session start, so add
    # both to that import list alongside home-manager's defaults.
    systemd.variables = [
      "DISPLAY"
      "HYPRLAND_INSTANCE_SIGNATURE"
      "WAYLAND_DISPLAY"
      "XDG_CURRENT_DESKTOP"
      "XDG_SESSION_TYPE"
      "GDK_SCALE"
      "PROTON_ENABLE_WAYLAND"
    ];

    # The XWayland root-cursor fix in the Lua needs the cursor file and the
    # nominal size; both come from stylix so a theme change cannot make the
    # xsetroot path stale.
    extraConfig =
      builtins.replaceStrings
      ["@cursor_path@" "@cursor_size@"]
      [
        "${config.home.homeDirectory}/.icons/${config.stylix.cursor.name}/cursors/left_ptr"
        (toString config.stylix.cursor.size)
      ]
      (builtins.readFile ./hyprland.lua);
  };
}
