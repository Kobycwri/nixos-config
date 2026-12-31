# Desktop shell parts: Waybar top bar, side peek hover strip, mako
# notifications, fuzzel launcher, hyprlock + hypridle lock/idle, wbg wallpaper
# and cliphist clipboard history.
# Background: docs/desktop.md
{
  config,
  pkgs,
  ...
}: let
  colors = config.lib.stylix.colors;
  color = name: "#${colors.${name}}";
  font = config.stylix.fonts.monospace.name;
  sans = config.stylix.fonts.sansSerif.name;
  wallpaper = config.stylix.image;

  # Tiny layer-shell strip on the right edge; pointer enter/leave runs
  # side-peek.sh show/hide. Built locally so no separate package is needed.
  sidePeek = pkgs.stdenv.mkDerivation {
    pname = "side-peek";
    version = "1";
    src = ./side-peek.c;
    dontUnpack = true;
    nativeBuildInputs = [pkgs.pkg-config pkgs.wayland-scanner pkgs.wayland-protocols];
    buildInputs = [pkgs.wayland];
    buildPhase = ''
      runHook preBuild
      wayland-scanner client-header ${pkgs.wlr-protocols}/share/wlr-protocols/unstable/wlr-layer-shell-unstable-v1.xml wlr-layer-shell-unstable-v1-client-protocol.h
      wayland-scanner private-code ${pkgs.wlr-protocols}/share/wlr-protocols/unstable/wlr-layer-shell-unstable-v1.xml protocol.c
      wayland-scanner private-code ${pkgs.wayland-protocols}/share/wayland-protocols/stable/xdg-shell/xdg-shell.xml xdg-shell-protocol.c
      $CC -O2 -Wall -Wextra -Werror -I. $(pkg-config --cflags wayland-client) -c "$src" -o side-peek.o
      $CC -O2 -Wall -Wextra -Werror -c protocol.c -o protocol.o
      $CC -O2 -Wall -Wextra -Werror -c xdg-shell-protocol.c -o xdg-shell-protocol.o
      $CC -O2 side-peek.o protocol.o xdg-shell-protocol.o $(pkg-config --libs wayland-client) -o side-peek
      runHook postBuild
    '';
    installPhase = ''
      runHook preInstall
      install -Dm755 side-peek $out/bin/side-peek
      runHook postInstall
    '';
    meta.description = "Edge hover strip that shows the MPD now-playing peek";
  };
in {
  # hyprlock authenticates through PAM under this service name.
  security.pam.services.hyprlock = {};

  home-manager.users.${config.primaryUser} = {
    config,
    localBuild,
    pkgs,
    ...
  }: let
    # systemd user units start without the session PATH, so the commands name
    # their store paths.
    hyprctl = "${pkgs.hyprland}/bin/hyprctl";
    lock = "${pkgs.procps}/bin/pidof hyprlock || ${pkgs.hyprlock}/bin/hyprlock --grace 3";
    scripts = "${config.home.homeDirectory}/.scripts";
    # mako 1.11 has no timeout countdown or hover pause; the patch adds %r
    # (seconds text plus a timeout fill, redrawn once a second) and
    # pause-on-hover.
    mako = localBuild pkgs (pkgs.mako.overrideAttrs (old: {
      patches = (old.patches or []) ++ [./mako-timeout.patch];
    }));
  in {
    home.packages = [pkgs.wbg sidePeek];

    programs = {
      fuzzel = {
        enable = true;
        settings.main.layer = "overlay";
      };

      hyprlock = {
        enable = true;
        settings = {
          general = {
            hide_cursor = true;
            ignore_empty_input = true;
          };
          input-field = {
            size = "300, 50";
            position = "0, -80";
            halign = "center";
            valign = "center";
            rounding = 0;
            outline_thickness = 2;
            dots_center = true;
            fade_on_empty = false;
          };
        };
      };

      # Top bar. Stylix's waybar target is disabled in stylix.nix so this CSS
      # is the whole style.
      waybar = {
        enable = true;
        systemd.enable = true;
        settings.mainBar = {
          layer = "top";
          position = "top";
          height = 40;
          spacing = 6;
          modules-left = ["hyprland/workspaces" "custom/mpris"];
          modules-center = ["clock"];
          modules-right = [
            "custom/vpn"
            "custom/cpu"
            "custom/ram"
            "wireplumber"
            "custom/dnd"
            "tray"
          ];

          "hyprland/workspaces" = {
            format = "{id}";
            sort-by = "id";
            all-outputs = true;
          };
          "custom/mpris" = {
            exec = "${scripts}/bar-status.sh music";
            return-type = "json";
            # now-playing.sh signals 8 on every change; no poll.
            signal = 8;
            # Song titles with & or < must not break Pango markup.
            escape = true;
            hide-empty-text = true;
            on-click = "${pkgs.playerctl}/bin/playerctl --player=mpd play-pause";
            on-click-middle = "${pkgs.playerctl}/bin/playerctl --player=mpd previous";
            on-click-right = "${pkgs.playerctl}/bin/playerctl --player=mpd next";
          };
          clock = {
            format = "{:%H:%M}";
            tooltip-format = "{:%A %d %B %Y}";
            interval = 60;
          };
          "custom/vpn" = {
            exec = "${scripts}/bar-status.sh vpn";
            return-type = "json";
            interval = 30;
            tooltip = false;
            on-click = "${scripts}/protonvpn.sh switch";
          };
          "custom/cpu" = {
            exec = "${scripts}/bar-status.sh cpu";
            return-type = "json";
            interval = 10;
            tooltip = false;
            on-click = "${scripts}/bar-status.sh cpu-click";
          };
          "custom/ram" = {
            exec = "${scripts}/bar-status.sh ram";
            return-type = "json";
            interval = 10;
            tooltip = false;
            on-click = "${scripts}/bar-status.sh ram-click";
          };
          wireplumber = {
            format = "{icon} {volume}%";
            format-muted = "󰝟 Muted";
            format-icons = ["󰖀" "󰕾"];
            scroll-step = 5;
            on-click = "${pkgs.foot}/bin/footclient -e ${pkgs.wiremix}/bin/wiremix";
            on-click-middle = "${pkgs.wireplumber}/bin/wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle";
            tooltip = false;
          };
          "custom/dnd" = {
            exec = "${scripts}/bar-status.sh dnd";
            return-type = "json";
            # Click reruns the module; SUPER+N signals 9; no poll.
            signal = 9;
            on-click = "${pkgs.mako}/bin/makoctl mode -t do-not-disturb";
            on-click-right = "${mako}/bin/makoctl restore";
            tooltip = false;
          };
          tray = {
            icon-size = 24;
            spacing = 6;
          };
        };
        style = ''
          * {
            font-family: "${font}";
            font-size: 10pt;
          }
          window#waybar {
            background-color: ${color "base00"};
            color: ${color "base05"};
            border-bottom: 1px solid ${color "base02"};
          }
          #workspaces button {
            padding: 0 6px;
            margin: 2px 1px;
            min-width: 22px;
            border-radius: 0;
            background: ${color "base02"};
            color: ${color "base05"};
          }
          #workspaces button.empty {
            background: transparent;
            color: ${color "base03"};
          }
          #workspaces button:hover,
          #workspaces button.workspace-hover {
            background: ${color "base03"};
            color: ${color "base00"};
          }
          #workspaces button.active {
            background: ${color "base0D"};
            color: ${color "base00"};
            font-weight: bold;
          }
          #workspaces button.urgent {
            background: ${color "base08"};
            color: ${color "base00"};
          }
          #custom-mpris {
            padding: 0 10px;
            color: ${color "base05"};
            font-size: 11pt;
          }
          #custom-mpris.paused { color: ${color "base04"}; }
          #clock { padding: 0 10px; font-weight: bold; font-size: 16pt; }
          #custom-cpu, #custom-ram, #wireplumber, #custom-vpn, #custom-dnd {
            padding: 0 8px;
            font-size: 12pt;
          }
          #custom-dnd { font-size: 16pt; }
          #wireplumber.muted { color: ${color "base0C"}; }
          #custom-vpn.off { color: ${color "base04"}; }
          #custom-vpn.active { color: ${color "base0C"}; }
          #custom-dnd.dnd { color: ${color "base08"}; }
          #tray { padding: 0 6px; }
          #tray menu { background-color: ${color "base01"}; color: ${color "base05"}; }
        '';
      };
    };

    services = {
      mako = {
        enable = true;
        package = mako;
        settings = {
          anchor = "top-right";
          layer = "overlay";
          width = 380;
          height = 120;
          margin = "48,8,8,8";
          padding = 10;
          border-size = 2;
          border-radius = 0;
          default-timeout = 5000;
          font = pkgs.lib.mkForce "${sans} 14";
          progress-color = pkgs.lib.mkForce "over ${color "base07"}";
          max-icon-size = 40;
          text-alignment = "right";
          pause-on-hover = true;
          format = "<b>%s</b>\\n%b\\n%r";
          icons = true;
          actions = true;
          "mode=do-not-disturb" = {
            invisible = true;
          };
          # Keep the hover card out of DND: it has no timeout and the daemon
          # dismisses it when the pointer leaves.
          "mode=do-not-disturb app-name=Peek" = {
            invisible = false;
          };
          "app-name=\"Now playing\"" = {
            anchor = "top-center";
            width = 300;
            height = 104;
            margin = 48;
            padding = 8;
            border-size = 2;
            border-color = color "base0D";
            border-radius = 0;
            background-color = "#1f1d2eff";
            text-color = "#e0def4";
            icons = true;
            max-icon-size = 48;
            icon-location = "left";
            actions = false;
            font = "${sans} 11";
            format = "<b>%s</b>\\n%b";
            text-alignment = "center";
            default-timeout = 3000;
            ignore-timeout = true;
          };
          "app-name=OSD" = {
            anchor = "bottom-center";
            width = 260;
            height = 48;
            margin = 18;
            padding = 8;
            border-size = 0;
            border-radius = 0;
            background-color = "#1f1d2eff";
            text-color = "#e0def4";
            progress-color = "over ${color "base07"}";
            icons = false;
            format = "%s";
            text-alignment = "center";
            pause-on-hover = false;
            default-timeout = 1200;
            ignore-timeout = true;
          };
          "app-name=Peek" = {
            anchor = "center-right";
            # Width is the 224 px art plus 12 px padding on each side.
            width = 248;
            height = 360;
            margin = 12;
            padding = 12;
            border-size = 0;
            border-radius = 0;
            background-color = "#1f1d2eff";
            text-color = "#e0def4";
            icons = true;
            max-icon-size = 224;
            icon-location = "top";
            actions = false;
            font = "${sans} 12";
            format = "<b>%s</b>\\n%b";
            text-alignment = "center";
            default-timeout = 0;
            ignore-timeout = true;
          };
        };
      };

      # Stores copied text and images; units start with the Wayland session.
      cliphist.enable = true;

      hypridle = {
        enable = true;
        settings = {
          general = {
            lock_cmd = lock;
            before_sleep_cmd = "${pkgs.systemd}/bin/loginctl lock-session";
            after_sleep_cmd = "${hyprctl} dispatch dpms on";
          };
          listener = [
            {
              timeout = 300;
              on-timeout = lock;
            }
            {
              timeout = 600;
              on-timeout = "${hyprctl} dispatch dpms off";
              on-resume = "${hyprctl} dispatch dpms on";
            }
          ];
        };
      };
    };

    systemd.user.services = {
      # mako's home-manager module ships no unit; this runs it from session start.
      mako = {
        Unit = {
          Description = "mako notification daemon";
          PartOf = [config.wayland.systemd.target];
          After = [config.wayland.systemd.target];
          ConditionEnvironment = "WAYLAND_DISPLAY";
          X-Restart-Triggers = [config.xdg.configFile."mako/config".source];
        };
        Service = {
          ExecStart = "${mako}/bin/mako";
          Restart = "always";
          RestartSec = "2s";
        };
        Install.WantedBy = [config.wayland.systemd.target];
      };

      # wbg draws the stylix image on every output; the stylix hyprpaper target
      # is disabled in stylix.nix.
      wallpaper = {
        Unit = {
          Description = "Wayland wallpaper (wbg)";
          PartOf = [config.wayland.systemd.target];
          After = [config.wayland.systemd.target];
          ConditionEnvironment = "WAYLAND_DISPLAY";
        };
        Service = {
          ExecStart = "${pkgs.wbg}/bin/wbg -s ${wallpaper}";
          Restart = "always";
          RestartSec = "2s";
        };
        Install.WantedBy = [config.wayland.systemd.target];
      };

      # The home-manager waybar unit does not set PATH; its custom modules run
      # shell scripts and need bash, systemctl and makoctl on PATH.
      waybar.Service.Environment = [
        "PATH=${config.home.profileDirectory}/bin:/run/current-system/sw/bin"
      ];
      # The module's reload trigger can leave new custom modules stale in a
      # live session; restart Waybar when the config or style changes.
      waybar.Unit.X-Restart-Triggers = [
        config.xdg.configFile."waybar/config".source
        config.xdg.configFile."waybar/style.css".source
      ];

      # The hover strip calls side-peek.sh show/hide; leaving the session
      # dismisses a card left on screen.
      side-peek = {
        Unit = {
          Description = "Edge hover strip for the now-playing side peek";
          PartOf = [config.wayland.systemd.target];
          After = [config.wayland.systemd.target "mako.service"];
          ConditionEnvironment = "WAYLAND_DISPLAY";
        };
        Service = {
          ExecStart = "${sidePeek}/bin/side-peek ${scripts}/side-peek.sh right";
          ExecStopPost = "${scripts}/side-peek.sh hide";
          Environment = ["PATH=${config.home.profileDirectory}/bin:/run/current-system/sw/bin"];
          Restart = "always";
          RestartSec = "2s";
        };
        Install.WantedBy = [config.wayland.systemd.target];
      };
    };
  };
}
