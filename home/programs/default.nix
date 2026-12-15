# Everyday packages for the `main` user: desktop apps, the screenshot and audio
# helpers Hyprland binds, and a few command-line tools. Programs that need more
# than a package entry get their own file in this directory.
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
    # Interactive tools for this user only; they used to be in
    # environment.systemPackages, which put them in every user's PATH.
    fastfetch
    nvtop
    dust
    # adb/fastboot, for the main user only; used to be system-wide.
    android-tools
    # polkit authentication agent for the Wayland session. The package only
    # ships libexec/hyprpolkitagent and no profile links libexec, so this
    # wrapper gives the autostart line in extra/hyprland.lua a plain command.
    (writeShellScriptBin "hyprpolkitagent" ''
      exec ${hyprpolkitagent}/libexec/hyprpolkitagent
    '')
    # notify-send, for theclicker-toggle.sh's started/stopped feedback and the
    # screenshot scripts' saved/failed notices.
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
    # mangohud itself comes from the system (modules/gaming/default.nix);
    # enabling the home module writes the Stylix-coloured MangoHud.conf.
    mangohud.enable = true;
    btop = {
      enable = true;
      # btop itself comes from the system as btop-cuda
      # (modules/core/default.nix); this only writes its config, so no second
      # copy is installed in the profile.
      package = null;
    };
  };

  # Keep the MPRIS daemon resident so media keys target the last-active player
  # instead of re-selecting one on every press.
  services.playerctld.enable = true;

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
