# Hyprland: compositor and portals on the system side, plus the user's session
# config (Lua keybinds and rules in ./hyprland.lua). Pulls in the theme and
# session tools its config expects. Background: docs/desktop.md
{config, ...}: {
  imports = [
    ./themes.nix
    ./session.nix
  ];

  programs.hyprland.enable = true;

  environment.sessionVariables = {
    NIXOS_OZONE_WL = "1";
  };

  # Luciole uses GVfs for Trash and remote mounts (also enables FUSE/udisks2).
  services.gvfs.enable = true;

  # Explicit portal choice: Hyprland for screenshots/screencast, GTK for file
  # pickers. `common` covers processes started outside the compositor.
  xdg.portal.config = {
    common.default = ["gtk"];
    hyprland = {
      default = ["hyprland" "gtk"];
      "org.freedesktop.impl.portal.FileChooser" = ["gtk"];
    };
  };

  home-manager.users.${config.primaryUser} = {
    config,
    pkgs,
    ...
  }: {
    # Hyprland creates hyprland-session.target; user units (waybar, side-peek,
    # mako, wallpaper, hypridle, polkit-gnome) must start after the compositor.
    wayland.systemd.target = "hyprland-session.target";

    # polkit-gnome is the GUI agent for prompts without a terminal; it runs as
    # a unit like the shell parts instead of being spawned by hyprland.lua.
    home.packages = [pkgs.polkit_gnome];

    systemd.user.services.polkit-gnome = {
      Unit = {
        Description = "Polkit GNOME authentication agent";
        PartOf = [config.wayland.systemd.target];
        After = [config.wayland.systemd.target];
        ConditionEnvironment = "WAYLAND_DISPLAY";
      };
      Service = {
        # A session started before the switch still runs the old
        # hyprpolkitagent, which blocks the new agent; stop it first so a live
        # switch needs no relogin.
        ExecStartPre = "-${pkgs.procps}/bin/pkill -x hyprpolkitagent";
        ExecStart = "${pkgs.polkit_gnome}/libexec/polkit-gnome-authentication-agent-1";
        Restart = "always";
        RestartSec = "2s";
      };
      Install.WantedBy = [config.wayland.systemd.target];
    };

    wayland.windowManager.hyprland = {
      enable = true;
      # Use the system's compositor and portal instead of a second copy.
      package = null;
      portalPackage = null;
      configType = "lua";

      # Variables for apps launched as systemd user services.
      systemd.variables = [
        "DISPLAY"
        "HYPRLAND_INSTANCE_SIGNATURE"
        "WAYLAND_DISPLAY"
        "XDG_CURRENT_DESKTOP"
        "XDG_SESSION_TYPE"
        "PROTON_ENABLE_WAYLAND"
      ];

      # Fill the stylix cursor path and size into the Lua config so a theme
      # change cannot leave xsetroot pointing at a missing file.
      extraConfig =
        builtins.replaceStrings
        ["@cursor_path@" "@cursor_size@"]
        [
          "${config.home.homeDirectory}/.icons/${config.stylix.cursor.name}/cursors/left_ptr"
          (toString config.stylix.cursor.size)
        ]
        (builtins.readFile ./hyprland.lua);
    };
  };
}
