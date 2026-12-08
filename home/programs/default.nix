{
  pkgs,
  config,
  ...
}: {
  home.packages = with pkgs; [
    gimp
    krita
    satty
    theclicker
    librewolf
    # notify-send, for theclicker-toggle.sh's started/stopped feedback.
    libnotify
    wl-clipboard
    playerctl
    grim
    grimblast
    slurp
    wayfreeze
    wiremix
    wl-gammarelay-rs
    rayburst
  ];

  programs = {
    foot.enable = true;
    fuzzel.enable = true;
    btop = {
      enable = true;
      package = null;
    };
  };

  gtk.iconTheme = {
    name = "Papirus-Dark";
    package = pkgs.papirus-icon-theme;
  };

  # Launcher for theclicker-toggle.sh from home/scripts, so the autoclicker is
  # started from the app launcher rather than a Hyprland keybind.
  xdg.desktopEntries."theclicker-toggle" = {
    name = "Toggle Autoclicker";
    comment = "Start or stop theclicker (hold mouse side button to click)";
    exec = "${config.home.homeDirectory}/.scripts/theclicker-toggle.sh";
    icon = "input-mouse";
    terminal = false;
    categories = ["Utility"];
    # home-manager has no `keywords` option for desktop entries.
    settings.Keywords = "click;autoclicker;mouse;";
  };
}
