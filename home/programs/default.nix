# Everyday packages for the `main` user: desktop apps, the screenshot and audio
# helpers Hyprland binds, and a few command-line tools. Programs that need more
# than a package entry get their own file in this directory.
{
  pkgs,
  lib,
  config,
  ...
}: let
  # GIMP and Krita are large multi-threaded image editors that allocate and free
  # tiles from different threads. glibc keeps the freed memory in per-thread
  # arenas; jemalloc returns it. Link the original package and replace only its
  # entry points, so desktop entries and plugins still work and nothing is
  # rebuilt.
  withJemalloc = pkg: bins:
    pkgs.symlinkJoin {
      name = "${pkg.name}-jemalloc";
      meta = pkg.meta // {outputsToInstall = ["out"];};
      paths = [pkg];
      nativeBuildInputs = [pkgs.makeWrapper];
      postBuild =
        lib.concatMapStrings (bin: ''
          rm $out/bin/${bin}
          makeWrapper ${pkg}/bin/${bin} $out/bin/${bin} \
            --set-default LD_PRELOAD "${pkgs.jemalloc}/lib/libjemalloc.so"
        '')
        bins;
    };
in {
  home.packages = with pkgs; [
    (withJemalloc gimp ["gimp" "gimp-3" "gimp-3.2"])
    (withJemalloc krita ["krita"])
    swappy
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
    # systemd's run0 (and so the sudo shim) starts `pkttyagent --fallback` when
    # it runs in a terminal. --fallback tells polkit to ignore the terminal
    # agent while the session's GUI agent (hyprpolkitagent) is registered, so
    # the prompt opens as a window. Dropping that one argument lets the
    # terminal agent answer the request instead; systemd only starts it when
    # there is a controlling terminal, so GUI-launched prompts still go to
    # hyprpolkitagent.
    (writeShellScriptBin "pkttyagent" ''
      args=()
      for arg in "$@"; do
        [ "$arg" = "--fallback" ] || args+=("$arg")
      done
      exec ${polkit.bin}/bin/pkttyagent "''${args[@]}"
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
    # Hyprland's Lua config merges ~/.Xresources into Xwayland and sets the X11
    # root cursor (cursor theme and size for Steam) on start and config reload.
    xrdb
    xsetroot
    wiremix
    wl-gammarelay-rs
    rayburst
  ];

  programs = {
    foot = {
      enable = true;
      # Roomier padding, a longer scrollback, and hide the pointer while
      # typing. Stylix still supplies the colours and font.
      settings = {
        main.pad = "10x10 center-when-maximized-and-fullscreen";
        scrollback.lines = 10000;
        mouse.hide-when-typing = "yes";
      };
    };
    # Themed command-line extras; Stylix writes their colour themes.
    bat.enable = true;
    yazi = {
      enable = true;
      enableNushellIntegration = true;
    };
    lazygit.enable = true;
    mpv.enable = true;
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
