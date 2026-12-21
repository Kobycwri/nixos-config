# System side of the Hyprland session: the compositor (XWayland included, as
# the module defaults to it), the portal backends (screenshots, file pickers,
# screen sharing) and the Wayland hint Electron/Chromium apps read. The user config is loaded by home-manager
# (home/programs/hyprland.nix); the lock screen and idle timer are Noctalia's
# (home/programs/noctalia.nix), which is why no lock/idle daemon is installed
# here.
_: {
  programs.hyprland.enable = true;

  # The polkit *daemon* is enabled by default; the GUI agent that answers its
  # prompts is a per-session program and is installed by home-manager
  # (home/programs/default.nix) and started from home/programs/hyprland.lua.
  # Terminal commands keep their prompts in the terminal: systemd tools via the
  # pkttyagent wrapper there and pkexec via the patched polkit package set in
  # modules/core/users.nix.

  environment.sessionVariables = {
    NIXOS_OZONE_WL = "1";
  };

  # Luciole uses GVfs for Trash and SFTP/SMB/WebDAV mounts. The module also
  # enables FUSE and udisks2, which its mount handling relies on.
  services.gvfs.enable = true;

  # XWayland stays at its default (enabled), since games and a few tools still
  # need it; nothing here overrides it.

  # The Hyprland and GNOME keyring modules provide the portal and its backends.
  # Spell out the selection for each desktop instead of leaving portal choice
  # to XDG_CURRENT_DESKTOP: Hyprland handles screenshots/screencast, but file
  # pickers and everything else go to the GTK portal, which is the one that
  # understands the desktop's GTK apps.
  xdg.portal.config = {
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
}
