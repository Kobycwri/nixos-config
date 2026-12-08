# System side of the Hyprland session: the compositor, XWayland, the portal
# backends (screenshots, file pickers, screen sharing) and the Wayland hint
# Electron/Chromium apps read. The user config is loaded by home-manager
# (home/programs/hyprland.nix).
{pkgs, ...}: {
  programs.hyprland = {
    enable = true;
    xwayland.enable = true;
  };

  environment.sessionVariables = {
    NIXOS_OZONE_WL = "1";
  };

  xdg.portal = {
    enable = true;
    extraPortals = with pkgs; [
      xdg-desktop-portal-hyprland
      xdg-desktop-portal-gtk
    ];
  };
}
