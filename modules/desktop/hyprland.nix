# System side of the Hyprland session: the compositor, XWayland, the portal
# backends (screenshots, file pickers, screen sharing) and the Wayland hint
# Electron/Chromium apps read. The user config is loaded by home-manager
# (home/programs/hyprland.nix); the lock screen and idle timer are Noctalia's
# (home/programs/noctalia.nix), which is why no lock/idle daemon is installed
# here.
{pkgs, ...}: {
  programs.hyprland = {
    enable = true;
    xwayland.enable = true;
  };

  environment.sessionVariables = {
    NIXOS_OZONE_WL = "1";
  };

  # Spell the backends out instead of leaving portal selection to
  # XDG_CURRENT_DESKTOP: Hyprland handles screenshots/screencast, but file
  # pickers and everything else go to the GTK portal, which is the one that
  # understands the desktop's GTK apps.
  xdg.portal = {
    enable = true;
    extraPortals = with pkgs; [
      xdg-desktop-portal-hyprland
      xdg-desktop-portal-gtk
    ];
    config = {
      # Desktops without a per-desktop block fall back to `common`. Without it,
      # a process that starts with XDG_CURRENT_DESKTOP unset (a systemd user
      # unit, anything spawned outside the compositor) finds no configuration
      # and xdg-desktop-portal logs "No portal configuration file found" before
      # using the backends' own defaults.
      common.default = ["gtk"];
      hyprland = {
        default = ["hyprland" "gtk"];
        "org.freedesktop.impl.portal.FileChooser" = ["gtk"];
      };
    };
  };
}
