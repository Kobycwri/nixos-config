-- Hyprland's whole config: loaded verbatim by home/programs/hyprland.nix
-- (configType = "lua") and checked for syntax by the `lua` check in flake.nix.
-- The scripts under $HOME/.scripts are linked there by home/scripts/default.nix.
-- Reload after editing with `hyprctl reload`.
--
-- Sections: 1 output, 2 general config, 3 workspaces, 4 autostart,
-- 5 keybinds, 6 window/layer rules.

local mainMod = "SUPER"
local ipc = "noctalia msg "

-- The one output every rule below names. home/scripts/gsr-common.sh records
-- this same screen (a shell script cannot read a Lua local), so changing
-- monitors means editing both; scripts/check.sh fails when the two values
-- disagree, and the recorder reports it when only one was updated.
local monitor = "HDMI-A-1"

-- 1. Output
hl.monitor({
	output = monitor,
	mode = "3840x2160@60",
	position = "0x0",
	scale = 1.5,
})

-- 2. Config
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
	-- Hyprland's hyprcursor path builds the XWayland root cursor from the
	-- output scale (36) and Catppuccin's 0.75 nominal-size ratio turns that into
	-- a 48 px image, which Xwayland presents at 1x and Hyprland scales to 72 px.
	-- Steam's top bar and resize edges inherit that root cursor. The Xcursor
	-- path instead loads nominal 24 as a 32 px image: the same 32 px cursor
	-- Steam gets from the theme, so it is scaled once (to 48 px, not 72 px).
	cursor = {
		enable_hyprcursor = false,
	},
	decoration = {
		rounding = 20,
		rounding_power = 2,

		shadow = {
			enabled = true,
			range = 4,
			render_power = 3,
		},

		blur = {
			enabled = true,
			xray = true,
			size = 3,
			passes = 1,
			vibrancy = 0.1696,
		},
	},
	animations = {
		enabled = true,
	},

	render = {
		-- 0 is Hyprland's default; 2 is "auto", which enables direct scanout
		-- only for a fullscreen window with the `game` content type (what
		-- gamescope sets). Always-on (1) also engages for video and for a
		-- fullscreen browser, and every entry into and exit from scanout is a
		-- mode switch the compositor has to absorb.
		direct_scanout = 2,
	},

	misc = {
		disable_hyprland_logo = true,
		disable_splash_rendering = true,
	},

	-- XWayland cannot do fractional scaling, so at this output's scale = 1.5
	-- X clients are drawn at 1x and upscaled by the compositor, which is what
	-- makes them look soft. Zero scaling draws them 1:1 on real pixels
	-- instead: sharp, but no longer sized by the monitor scale, so each
	-- toolkit has to scale itself (section 2a).
	xwayland = {
		force_zero_scaling = true,
	},
})

-- 2a. XWayland toolkit scaling
-- GDK_SCALE is the only session-wide lever that is safe: GTK ignores it on
-- Wayland, and it is integer-only, so 2 is 33% over the compositor's 1.5
-- (1 would be 33% under). QT_SCALE_FACTOR is deliberately not set: Qt
-- multiplies it by the compositor scale, so a global 1.5 would render
-- Wayland-native Qt apps (Krita) at 2.25. An X11-only Qt app needs it in its
-- own desktop entry instead. home/programs/hyprland.nix adds GDK_SCALE to the
-- systemd import list too, so apps Noctalia starts as systemd user services
-- get it.
hl.env("GDK_SCALE", "2")

-- 2b. Animations
-- Hyprland ships these as its default config (share/hypr/hyprland.lua in the
-- package); this file replaces that config wholesale, so the curves and rules
-- have to be declared here too or the animation tree has nothing to inherit.
-- Values are upstream's, including the ~194 ms fade for a workspace change,
-- which is also the cheapest style to render at 4K.
hl.curve("easeOutQuint", {type = "bezier", points = {{0.23, 1}, {0.32, 1}}})
hl.curve("easeInOutCubic", {type = "bezier", points = {{0.65, 0.05}, {0.36, 1}}})
hl.curve("linear", {type = "bezier", points = {{0, 0}, {1, 1}}})
hl.curve("almostLinear", {type = "bezier", points = {{0.5, 0.5}, {0.75, 1}}})
hl.curve("quick", {type = "bezier", points = {{0.15, 0}, {0.1, 1}}})
hl.curve("easy", {type = "spring", mass = 1, stiffness = 238.1191, damping = 24.21279333})

hl.animation({leaf = "global", enabled = true, speed = 10, bezier = "default"})
hl.animation({leaf = "border", enabled = true, speed = 5.39, bezier = "easeOutQuint"})
hl.animation({leaf = "windows", enabled = true, speed = 4.79, spring = "easy"})
hl.animation({leaf = "windowsIn", enabled = true, speed = 4.1, spring = "easy", style = "popin 87%"})
hl.animation({leaf = "windowsOut", enabled = true, speed = 1.49, bezier = "linear", style = "popin 87%"})
hl.animation({leaf = "fadeIn", enabled = true, speed = 1.73, bezier = "almostLinear"})
hl.animation({leaf = "fadeOut", enabled = true, speed = 1.46, bezier = "almostLinear"})
hl.animation({leaf = "fade", enabled = true, speed = 3.03, bezier = "quick"})
hl.animation({leaf = "layers", enabled = true, speed = 3.81, bezier = "easeOutQuint"})
hl.animation({leaf = "layersIn", enabled = true, speed = 4, bezier = "easeOutQuint", style = "fade"})
hl.animation({leaf = "layersOut", enabled = true, speed = 1.5, bezier = "linear", style = "fade"})
hl.animation({leaf = "fadeLayersIn", enabled = true, speed = 1.79, bezier = "almostLinear"})
hl.animation({leaf = "fadeLayersOut", enabled = true, speed = 1.39, bezier = "almostLinear"})
hl.animation({leaf = "workspaces", enabled = true, speed = 1.94, bezier = "almostLinear", style = "fade"})
hl.animation({leaf = "workspacesIn", enabled = true, speed = 1.21, bezier = "almostLinear", style = "fade"})
hl.animation({leaf = "workspacesOut", enabled = true, speed = 1.94, bezier = "almostLinear", style = "fade"})
hl.animation({leaf = "zoomFactor", enabled = true, speed = 7, bezier = "quick"})

-- 3. Workspaces (persistent, with names shown by Noctalia)
hl.workspace_rule({ workspace = "1", monitor = monitor, persistent = true, default_name = "web" })
hl.workspace_rule({ workspace = "2", monitor = monitor, persistent = true, default_name = "code" })
hl.workspace_rule({ workspace = "3", monitor = monitor, persistent = true, default_name = "chat" })
hl.workspace_rule({ workspace = "4", monitor = monitor, persistent = true, default_name = "game" })
hl.workspace_rule({ workspace = "5", monitor = monitor, persistent = true, default_name = "design" })

-- 4. Autostart (the colour-temperature daemon, the polkit agent, muting the
-- mic). Noctalia is not here: it is the idle daemon and the lock screen
-- (home/programs/noctalia.nix), so a systemd user unit starts it and restarts
-- it if it dies; its IPC is how the keybinds below drive it. hyprpolkitagent
-- answers polkit prompts for GUI apps (pkexec, partition tools, some
-- Flatpak/Steam actions) and is a small wrapper around the package's libexec
-- binary; see home/programs/default.nix. A terminal `run0` prompts in the
-- terminal instead, through the pkttyagent wrapper in that file.
--
-- Hyprland fixes the X11 root cursor only when XWayland starts, so a reload
-- leaves an old cursor in place. Chromium-based Steam also reads the cursor
-- theme from X resources instead of XCURSOR_THEME. Merge ~/.Xresources and set
-- the root cursor from the theme at the configured nominal size (24, a 32 px
-- image) on both start and reload, retrying while Xwayland is still coming up.
-- hyprland.nix fills in the cursor path and size from the stylix settings, so
-- a theme change cannot leave this pointing at a cursor that does not exist.
local cursor_path = "@cursor_path@"
local cursor_size = "@cursor_size@"

local function fix_xwayland_cursor()
	hl.exec_cmd(
		"for _ in 1 2 3 4 5 6 7 8 9 10; do "
			.. "xrdb -merge \"$HOME/.Xresources\" && "
			.. "xsetroot -xcf \"" .. cursor_path .. "\" " .. cursor_size .. " && exit 0; "
			.. "sleep 0.5; done"
	)
end

hl.on("config.reloaded", fix_xwayland_cursor)
hl.on("hyprland.start", function()
	fix_xwayland_cursor()
	hl.exec_cmd("wl-gammarelay-rs")
	hl.exec_cmd("hyprpolkitagent")
	hl.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ 1")
end)

-- 5. Keybinds
-- System & Session
hl.bind(mainMod .. " + Return", hl.dsp.exec_cmd("foot"))
hl.bind(mainMod .. " + BackSpace", hl.dsp.window.close())
hl.bind(mainMod .. " + SHIFT + M", hl.dsp.exit())
hl.bind(mainMod .. " + V", hl.dsp.window.float({ action = "toggle" }))
hl.bind(mainMod .. " + F", hl.dsp.window.fullscreen({ action = "toggle" }))
-- Noctalia owns the lock surface; a second request while locked is a no-op.
hl.bind(mainMod .. " + L", hl.dsp.exec_cmd(ipc .. "session lock"))

-- Focus (Arrows)
hl.bind(mainMod .. " + Left", hl.dsp.focus({ direction = "l" }))
hl.bind(mainMod .. " + Right", hl.dsp.focus({ direction = "r" }))
hl.bind(mainMod .. " + Up", hl.dsp.focus({ direction = "u" }))
hl.bind(mainMod .. " + Down", hl.dsp.focus({ direction = "d" }))

-- Move and resize window
-- Drag a window with SUPER + left click and resize it with SUPER + right click.
hl.bind(mainMod .. " + mouse:272", hl.dsp.window.drag(), { mouse = true })
hl.bind(mainMod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })
hl.bind(mainMod .. " + SHIFT + Left", hl.dsp.window.move({ direction = "l" }))
hl.bind(mainMod .. " + SHIFT + Right", hl.dsp.window.move({ direction = "r" }))
hl.bind(mainMod .. " + SHIFT + Up", hl.dsp.window.move({ direction = "u" }))
hl.bind(mainMod .. " + SHIFT + Down", hl.dsp.window.move({ direction = "d" }))

-- Workspaces 1-9
for i = 1, 9 do
	hl.bind(mainMod .. " + " .. i, hl.dsp.focus({ workspace = i }))
	hl.bind(mainMod .. " + SHIFT + " .. i, hl.dsp.window.move({ workspace = i }))
end

-- Tools & Screenshots
hl.bind(mainMod .. " + Insert", hl.dsp.exec_cmd("wl-paste -t image/png | swappy -f -"))
hl.bind("Print", hl.dsp.exec_cmd("$HOME/.scripts/screenshot-region.sh"))
hl.bind(mainMod .. " + Print", hl.dsp.exec_cmd("$HOME/.scripts/screenshot-window.sh"))
hl.bind("ALT + Print", hl.dsp.exec_cmd("$HOME/.scripts/screenshot-full.sh"))

-- Replay buffer (gpu-screen-recorder). F9 starts or stops it, F10 saves the
-- last 30 s of it. Both scripts talk to the same $XDG_RUNTIME_DIR/gsr.sock, so
-- F10 knows whether F9 has run; settings are in home/scripts/gsr-common.sh.
hl.bind(mainMod .. " + F9", hl.dsp.exec_cmd("$HOME/.scripts/gsr-toggle.sh"))
hl.bind(mainMod .. " + F10", hl.dsp.exec_cmd("$HOME/.scripts/gsr-clip.sh"))

-- Push to Talk (Mouse 4 / BTN_SIDE)
-- Deliberately not `locked`: a stray click on the lock screen must not unmute
-- the microphone. Press to unmute:
hl.bind("mouse:275", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ 0"))

-- Release to mute:
hl.bind("mouse:275", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ 1"), { release = true })

-- Keyboard equivalent of the push-to-talk toggle. Not `locked` either, so a
-- passer-by cannot unmute the microphone on the lock screen.
hl.bind("XF86AudioMicMute", hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"))

-- Media Keys (Playback)
-- The note key opens the terminal player; the playback keys below stay on
-- playerctl so pressing play never starts a second player. SUPER+M is the
-- keyboard-only equivalent. This keyboard sends XF86Tools for that key, not
-- the XF86AudioMedia / XF86Music most keyboards use.
hl.bind("XF86Tools", hl.dsp.exec_cmd("foot -e rmpc"))
hl.bind(mainMod .. " + M", hl.dsp.exec_cmd("foot -e rmpc"))

hl.bind("XF86AudioPlay", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
hl.bind("XF86AudioPause", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
hl.bind("XF86AudioNext", hl.dsp.exec_cmd("playerctl next"), { locked = true })
hl.bind("XF86AudioPrev", hl.dsp.exec_cmd("playerctl previous"), { locked = true })
hl.bind("XF86AudioStop", hl.dsp.exec_cmd("playerctl stop"), { locked = true })

-- Switch which player the plain media keys control. playerctld keeps the
-- order; shift/unshift move to the next/previous controllable player.
hl.bind(mainMod .. " + XF86AudioNext", hl.dsp.exec_cmd("playerctld shift"), { locked = true })
hl.bind(mainMod .. " + XF86AudioPrev", hl.dsp.exec_cmd("playerctld unshift"), { locked = true })

-- Noctalia UI & Hardware Controls
hl.bind(mainMod .. " + Space", hl.dsp.exec_cmd(ipc .. "panel-toggle launcher"))
hl.bind(mainMod .. " + S", hl.dsp.exec_cmd(ipc .. "panel-toggle control-center"))
hl.bind(mainMod .. " + comma", hl.dsp.exec_cmd(ipc .. "settings-toggle"))
hl.bind("ALT + Tab", hl.dsp.exec_cmd(ipc .. "window-switcher hold"))
hl.bind("ALT + SHIFT + Tab", hl.dsp.exec_cmd(ipc .. "window-switcher hold reverse"))

hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd(ipc .. "volume-up"))
hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd(ipc .. "volume-down"))
hl.bind("XF86AudioMute", hl.dsp.exec_cmd(ipc .. "volume-mute"))
hl.bind("XF86MonBrightnessUp", hl.dsp.exec_cmd(ipc .. "brightness-up"))
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd(ipc .. "brightness-down"))

hl.bind(
	mainMod .. " + XF86AudioMute",
	hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle"),
	{ locked = true }
)
hl.bind(
	mainMod .. " + XF86AudioRaiseVolume",
	hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SOURCE@ 5%+"),
	{ locked = true, repeating = true }
)
hl.bind(
	mainMod .. " + XF86AudioLowerVolume",
	hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SOURCE@ 5%-"),
	{ locked = true, repeating = true }
)

hl.bind(
	mainMod .. " + F5",
	hl.dsp.exec_cmd("busctl --user -- call rs.wl-gammarelay / rs.wl.gammarelay UpdateBrightness d -0.02"),
	{ repeating = true }
)
hl.bind(
	mainMod .. " + F6",
	hl.dsp.exec_cmd("busctl --user -- call rs.wl-gammarelay / rs.wl.gammarelay UpdateBrightness d +0.02"),
	{ repeating = true }
)
hl.bind(
	mainMod .. " + SHIFT + F5",
	hl.dsp.exec_cmd("busctl --user -- call rs.wl-gammarelay / rs.wl.gammarelay UpdateTemperature n -100"),
	{ repeating = true }
)
hl.bind(
	mainMod .. " + SHIFT + F6",
	hl.dsp.exec_cmd("busctl --user -- call rs.wl-gammarelay / rs.wl.gammarelay UpdateTemperature n +100"),
	{ repeating = true }
)

-- 6. Window and layer rules
-- Stop apps from moving themselves when their title bar is dragged.
hl.window_rule({
	match = { class = ".*" },
	no_xdg_drags = true,
})

-- hyprpolkitagent's password dialog is a floating window with app class
-- "hyprpolkitagent". With the default input.follow_mouse = 1, moving the cursor
-- onto another window refocuses that window, so the password would go to the
-- window behind the prompt. stay_focused holds keyboard focus on the dialog
-- while it is visible; closing or cancelling it releases focus.
hl.window_rule({
	match = { class = "^hyprpolkitagent$" },
	stay_focused = true,
})

hl.window_rule({
	match = { class = "dev.noctalia.Noctalia" },
	float = true,
	size = "monitor_w*0.5625 monitor_h*0.85",
})

-- Faugus Launcher is a floating launcher; keep it floating now that the patch
-- in modules/gaming/default.nix makes its List window resizable.
hl.window_rule({
	match = { class = "^io\\.github\\.Faugus\\.faugus-launcher$" },
	float = true,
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

-- Gamescope rule for low-latency integer scaling
hl.window_rule({
	match = { class = "^gamescope$" },
	fullscreen = true,
	immediate = true, -- Enables tearing/immediate flips for zero input lag
})

-- Fix screenshot animation issues
hl.layer_rule({
	name = "screenshot-no-anim",
	match = {
		namespace = "^(wayfreeze|selection)$",
	},
	no_anim = true,
})
