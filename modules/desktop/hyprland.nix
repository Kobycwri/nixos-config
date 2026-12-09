# System side of the Hyprland session: the compositor, XWayland, the portal
# backends (screenshots, file pickers, screen sharing) and the Wayland hint
# Electron/Chromium apps read. The user config is loaded by home-manager
# (home/programs/hyprland.nix).
{pkgs, ...}: {
  programs.hyprland = {
    enable = true;
    xwayland.enable = true;
  };

  # Screen locking. hyprlock authenticates through PAM, so its service has to
  # exist here; the configs are in home/programs/hyprland.nix. The NixOS
  # `programs.hyprlock` module is not used because it force-enables a hypridle
  # unit bound to graphical-session.target, which nothing starts on this
  # machine (there is no display manager); hypridle is started from
  # extra/hyprland.lua instead.
  environment.systemPackages = with pkgs; [
    hyprlock
    hypridle
  ];

  security.pam.services.hyprlock = {};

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
    config.hyprland = {
      default = ["hyprland" "gtk"];
      "org.freedesktop.impl.portal.FileChooser" = ["gtk"];
    };
  };
}
