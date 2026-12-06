{ pkgs, ... }:

{
  home.packages = [
    pkgs.wl-clipboard
    pkgs.playerctl
    pkgs.librewolf
    pkgs.broot
    pkgs.theclicker
  ];

  wayland.windowManager.hyprland = {
    enable = true;
    configType = "lua";

    # We use extraConfig to write clean, native Lua directly:
    extraConfig = ''
      local mod = "SUPER"
      local ipc = "noctalia msg "

      -- 1. Output
      hl.monitor({
        output = "HDMI-A-1",
        mode = "1920x1080@60",
        position = "0x0",
        scale = 1,
      })

      -- 2. Performance & Stripped Effects (Zero VRAM/Lag on NVIDIA)
      hl.config({
        general = {
          gaps_in = 5,
          gaps_out = 10,
        },
        input = {
          kb_layout = "gb",
          repeat_delay = 250,
          repeat_rate = 40,
          accel_profile = "flat",
        },
        decoration = {
          rounding = 20,
          rounding_power = 2,

          shadow = {
            enabled = true,
            range = 4,
            render_power = 3,
            color = 0xee1a1a1a,
          },

          blur = {
            enabled = true,
            xray = true,
            size = 3,
            passes = 2,
            vibrancy = 0.1696,
          },
        },
        animations = {
          enabled = true,
        },
        misc = {
          disable_hyprland_logo = true,
          disable_splash_rendering = true,
        },
      })

      hl.workspace_rule({ workspace = "1", monitor = "HDMI-A-1", persistent = true, default_name = "web" })
      hl.workspace_rule({ workspace = "2", monitor = "HDMI-A-1", persistent = true, default_name = "code" })
      hl.workspace_rule({ workspace = "3", monitor = "HDMI-A-1", persistent = true, default_name = "chat" })
      hl.workspace_rule({ workspace = "4", monitor = "HDMI-A-1", persistent = true, default_name = "game" })
      hl.workspace_rule({ workspace = "5", monitor = "HDMI-A-1", persistent = true, default_name = "design" })

      -- 3. Autostart Noctalia on launch
      hl.on("hyprland.start", function()
        hl.exec_cmd("noctalia")
      end)

      -- 4. Keybindings
      hl.bind(mod .. " + Return", hl.dsp.exec_cmd("foot"))
      hl.bind(mod .. " + BackSpace", hl.dsp.window.close())
      hl.bind(mod .. " + Space", hl.dsp.exec_cmd("noctalia-launcher"))

      -- Focus (Arrows)
      hl.bind(mod .. " + Left", hl.dsp.focus({ direction = "l" }))
      hl.bind(mod .. " + Right", hl.dsp.focus({ direction = "r" }))
      hl.bind(mod .. " + Up", hl.dsp.focus({ direction = "u" }))
      hl.bind(mod .. " + Down", hl.dsp.focus({ direction = "d" }))

      -- Move window
      hl.bind(mod .. " + SHIFT + Left", hl.dsp.window.move({ direction = "l" }))
      hl.bind(mod .. " + SHIFT + Right", hl.dsp.window.move({ direction = "r" }))
      hl.bind(mod .. " + SHIFT + Up", hl.dsp.window.move({ direction = "u" }))
      hl.bind(mod .. " + SHIFT + Down", hl.dsp.window.move({ direction = "d" }))

      -- Workspaces 1-5
      for i = 1, 5 do
        hl.bind(mod .. " + " .. i, hl.dsp.focus({ workspace = i }))
        hl.bind(mod .. " + SHIFT + " .. i, hl.dsp.window.move({ workspace = i }))
      end

      -- Tools & Screenshots
      hl.bind(mod .. " + SHIFT + B", hl.dsp.exec_cmd("foot -e broot"))
      hl.bind(mod .. " + Insert", hl.dsp.exec_cmd("wl-paste -t image/png | satty -f -"))
      hl.bind("Print", hl.dsp.exec_cmd("$HOME/.scripts/screenshot-region.sh"))
      hl.bind(mod .. " + Print", hl.dsp.exec_cmd("$HOME/.scripts/screenshot-window.sh"))
      hl.bind("ALT + Print", hl.dsp.exec_cmd("$HOME/.scripts/screenshot-full.sh"))

      -- Media Keys
      --hl.bind("XF86AudioMute", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle"), { locked = true })
      hl.bind("XF86AudioPlay", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
      hl.bind("XF86AudioPause", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
      hl.bind("XF86AudioNext", hl.dsp.exec_cmd("playerctl next"), { locked = true })
      hl.bind("XF86AudioPrev", hl.dsp.exec_cmd("playerctl previous"), { locked = true })
      hl.bind("XF86AudioStop", hl.dsp.exec_cmd("playerctl stop"), { locked = true })
      --hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%+"), { locked = true, repeating = true })
      --hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-"), { locked = true, repeating = true })

      -- Core binds
      hl.bind(mainMod .. "+Space", hl.dsp.exec_cmd(ipc .. "panel-toggle launcher"))
      hl.bind(mainMod .. "+S", hl.dsp.exec_cmd(ipc .. "panel-toggle control-center"))
      hl.bind(mainMod .. "+comma", hl.dsp.exec_cmd(ipc .. "settings-toggle"))
      hl.bind("ALT + Tab", hl.dsp.exec_cmd(ipc .. "window-switcher hold"))
      hl.bind("ALT + SHIFT + Tab", hl.dsp.exec_cmd(ipc .. "window-switcher hold reverse"))

      -- Media keys
      hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd(ipc .. "volume-up"))
      hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd(ipc .. "volume-down"))
      hl.bind("XF86AudioMute", hl.dsp.exec_cmd(ipc .. "volume-mute"))
      hl.bind("XF86MonBrightnessUp", hl.dsp.exec_cmd(ipc .. "brightness-up"))
      hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd(ipc .. "brightness-down"))

      -- Noctalia Settings
      hl.window_rule({
          match = { class = "dev.noctalia.Noctalia" },
          float = true,
          size = "monitor_w*0.5625 monitor_h*0.85",
      })

      hl.layer_rule({
        name = "noctalia-no-anim",
        match = {
          namespace = "^noctalia-(bar-.+|notification|dock|panel|attached-panel|osd|window-switcher)$",
        },
        no_anim = true,
      })

      hl.layer_rule({
        name = "noctalia-blur",
        match = {
          namespace = "^noctalia-(bar-.+|notification|dock|panel|attached-panel|osd|window-switcher)$",
        },
        ignore_alpha = 0.5,
        blur = true,
        blur_popups = true,
      })
    '';
  };
}
