# Everyday packages for the `main` user: desktop apps, the screenshot and audio
# helpers Hyprland binds, and a few command-line tools. Large or independent
# program configs get their own file in this directory; small entries stay here.
{
  pkgs,
  config,
  ...
}: {
  imports = [
    ./amethyst.nix
    ./atomic-chat.nix
    ./browsers.nix
    ./coding.nix
    ./hyprland.nix
    ./llm.nix
    ./music.nix
    ./noctalia.nix
    ./nushell.nix
    ./steam.nix
  ];

  home.packages = with pkgs; [
    gimp
    krita
    swappy
    theclicker
    librewolf
    # Main GUI file manager: drag files to other apps, browse/extract archives,
    # preview images and documents. Yazi stays installed for terminal work.
    luciole
    # Interactive tools for this user only; they used to be in
    # environment.systemPackages, which put them in every user's PATH.
    fastfetch
    nvtop
    dust
    # Yazi's `/` name search and `?` content search call fd and rg.
    fd
    ripgrep
    # Simple extract/compress/list command; the -rar build adds RAR support.
    # Yazi's archive preview and extraction use 7zz.
    ouch-rar
    # adb/fastboot, for the main user only; used to be system-wide.
    android-tools
    # polkit authentication agent for the Wayland session. The package only
    # ships libexec/hyprpolkitagent and no profile links libexec, so this
    # wrapper gives the autostart line in hyprland.lua a plain command.
    (writeShellScriptBin "hyprpolkitagent" ''
      exec ${hyprpolkitagent}/libexec/hyprpolkitagent
    '')
    # systemd tools (run0 and so the sudo shim, systemctl, loginctl, ...) start
    # `pkttyagent --fallback` when they run in a terminal. --fallback tells
    # polkit to ignore the terminal agent while the session's GUI agent
    # (hyprpolkitagent) is registered, so the prompt opens as a window.
    # Dropping that one argument lets the terminal agent answer the request
    # instead; systemd only starts it when there is a controlling terminal, so
    # GUI-launched prompts still go to hyprpolkitagent. pkexec in a terminal is
    # handled by the patch in modules/core/users.nix.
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
    grim
    grimblast
    slurp
    wayfreeze
    # pnmtopng encodes the region script's raw PPM after wayfreeze is dismissed,
    # so PNG compression no longer runs while the screen is frozen.
    netpbm
    # Hyprland's Lua config merges ~/.Xresources into Xwayland and sets the X11
    # root cursor (cursor theme and size for Steam) on start and config reload.
    xrdb
    xsetroot
    wiremix
    wl-gammarelay-rs
    rayburst
  ];

  # Stylix's MangoHud font block sets font_size = 10 with font_scale = 1.33333.
  # The 10 px font atlas is stretched, which softens the text, and 13 px is
  # tiny on the 3840x2160 output. The size is set in the settings below at
  # real pixel size instead, with font_scale left at its default of 1.0.
  stylix.targets.mangohud.fonts.enable = false;

  programs = {
    foot = {
      enable = true;
      # Start the server with the Hyprland session so footclient windows
      # share its fonts and glyph cache and open faster. The user unit runs
      # foot --server until the session target stops.
      server.enable = true;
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
    # Kept for terminal work; luciole is the default GUI file manager.
    yazi = {
      enable = true;
      enableNushellIntegration = true;
      # Yazi's built-in archive previewer finds 7zz from systemPackages.
    };
    lazygit.enable = true;
    mpv.enable = true;
    # Installed here for this user, with a Stylix-coloured MangoHud.conf.
    # FPS, frametime, GPU/CPU load and throttling are on by default; these add
    # the data needed to spot a VRAM, temperature or power limit.
    mangohud = {
      enable = true;
      settings = {
        # 24 px (MangoHud's default) times the monitor's 1.5 scale.
        font_size = 36;
        font_size_text = 36;
        vram = true;
        ram = true;
        gpu_temp = true;
        gpu_power = true;
        gpu_core_clock = true;
        gpu_mem_clock = true;
        cpu_temp = true;
        cpu_power = true;
        gamemode = true;
      };
    };
    btop = {
      enable = true;
      # btop itself comes from the system as btop-cuda
      # (modules/core/default.nix); this only writes its config, so no second
      # copy is installed in the profile.
      package = null;
    };
  };

  # Keep the MPRIS daemon resident so media keys target the last-active player
  # instead of re-selecting one on every press. playerctl 2.4.1 can crash while
  # a player appears or vanishes during enumeration, and the home-manager unit
  # has no restart policy, so a crash left SUPER+media dead until the next
  # login.
  services.playerctld.enable = true;
  systemd.user.services.playerctld.Service = {
    Restart = "on-failure";
    RestartSec = "2s";
  };

  xdg.desktopEntries = {
    # xdg-open ignores Terminal=true and runs yazi directly, which exits
    # without a terminal (faugus's "Open game location" did nothing). This
    # handler opens Yazi in a foot window and stays available as a fallback;
    # browsers.nix makes Luciole the default for directories.
    "yazi-directory" = {
      name = "Yazi (directory)";
      comment = "Open a directory in Yazi";
      exec = "footclient -e yazi %f";
      terminal = false;
      noDisplay = true;
      mimeType = ["inode/directory"];
    };
    # Launcher for theclicker-toggle.sh from home/scripts, so the autoclicker
    # is started from the app launcher rather than a Hyprland keybind.
    "theclicker-toggle" = {
      name = "Toggle Autoclicker";
      comment = "Start or stop theclicker (hold mouse side button to click)";
      exec = "${config.home.homeDirectory}/.scripts/theclicker-toggle.sh";
      icon = "input-mouse";
      terminal = false;
      categories = ["Utility"];
      # home-manager has no `keywords` option for desktop entries.
      settings.Keywords = "click;autoclicker;mouse;";
    };
    # Launcher for ip-toggle.sh from home/scripts, so the wired address can be
    # switched between 192.168.0.136 and 192.168.0.201 from the app launcher.
    "ip-toggle" = {
      name = "Toggle Wired IP";
      comment = "Switch enp34s0 between 192.168.0.136 and 192.168.0.201";
      exec = "${config.home.homeDirectory}/.scripts/ip-toggle.sh";
      icon = "network-wired";
      terminal = false;
      categories = ["Network"];
      # home-manager has no `keywords` option for desktop entries.
      settings.Keywords = "ip;address;network;toggle;136;201;";
    };
  };
}
