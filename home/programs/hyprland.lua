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
		-- Master switch for the window rule's `immediate` (tearing) effect.
		-- Without it Hyprland logs a warning and ignores the gamescope rule.
		allow_tearing = true,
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

		-- Shadows and blur are off: both add extra GPU passes over the 4K
		-- desktop and neither is visible on the solid panels and windows here.
		shadow = {
			enabled = false,
			range = 4,
			render_power = 3,
		},

		blur = {
			enabled = false,
			xray = true,
			size = 3,
			passes = 1,
			vibrancy = 0.1696,
		},
	},
	-- Animations add redraws on every window, workspace and layer change.
	-- The curves and rules in section 2b stay, so `true` turns them back on.
	animations = {
		enabled = false,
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
		-- Do not load Hyprland's bundled wallpapers (0 and 1 both disable
		-- them); Noctalia draws the desktop background here.
		force_default_wallpaper = 0,
	},

	-- Do not open Hyprland's update-news or donation popups.
	ecosystem = {
		no_update_news = true,
		no_donation_nag = true,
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
-- They are disabled in section 2 for performance; keeping the declarations
-- means enabling them again is one flag. Values are upstream's, including the
-- ~194 ms fade for a workspace change, which is also the cheapest style to
-- render at 4K.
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

-- 3. Workspaces (persistent, with Nerd Font glyph names shown by Noctalia)
local workspace_names = {
	"", -- 1 web (globe)
	"", -- 2 code (code)
	"", -- 3 chat (comments)
	"", -- 4 game (gamepad)
	"", -- 5 design (paint brush)
	"", -- 6 media (music)
	"", -- 7 files (folder)
	"", -- 8 notes (pencil)
	"", -- 9 term (terminal)
	"", -- 10 misc (ellipsis)
}

for i, name in ipairs(workspace_names) do
	hl.workspace_rule({ workspace = tostring(i), monitor = monitor, persistent = true, default_name = name })
end

-- Hyprland applies default_name only when a workspace is created, so existing
-- workspaces keep their old names after a reload. Rename them on reload too.
local function apply_workspace_names()
	for i, name in ipairs(workspace_names) do
		local workspace = hl.get_workspace(i)
		if workspace and workspace.name ~= name then
			hl.dispatch(hl.dsp.workspace.rename({ workspace = i, name = name }))
		end
	end
end

-- 4. Autostart (the colour-temperature daemon, the polkit agent, muting the
-- mic). Noctalia is not here: it is the idle daemon and the lock screen
-- (home/programs/noctalia.nix), so a systemd user unit starts it and restarts
-- it if it dies; its IPC is how the keybinds below drive it. The Foot server
-- also runs as a systemd user unit started by the session target
-- (home/programs/default.nix); the terminal keybinds below use footclient to
-- open windows in it. hyprpolkitagent
-- answers polkit prompts for GUI apps (partition tools, some Flatpak/Steam
-- actions) and is a small wrapper around the package's libexec binary; see
-- home/programs/default.nix. Terminal commands prompt in the terminal instead:
-- systemd tools (run0, the sudo shim, systemctl, ...) through the pkttyagent
-- wrapper in that file, and pkexec through the patched package in
-- modules/core/users.nix.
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
hl.on("config.reloaded", apply_workspace_names)
hl.on("hyprland.start", function()
	fix_xwayland_cursor()
	hl.exec_cmd("wl-gammarelay-rs")
	hl.exec_cmd("hyprpolkitagent")
	hl.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ 1")
end)

-- 5. Keybinds
-- Apps & Session
hl.bind(mainMod .. " + Return", hl.dsp.exec_cmd("footclient"))
hl.bind(mainMod .. " + B", hl.dsp.exec_cmd("librewolf"))
hl.bind(mainMod .. " + E", hl.dsp.exec_cmd("footclient -e yazi"))
hl.bind(mainMod .. " + BackSpace", hl.dsp.window.close())
hl.bind(mainMod .. " + SHIFT + M", hl.dsp.exit())
hl.bind(mainMod .. " + V", hl.dsp.window.float({ action = "toggle" }))
hl.bind(mainMod .. " + F", hl.dsp.window.fullscreen({ action = "toggle" }))
-- ALT + F maximises: the window fills the screen and keeps the gaps and
-- border. Hyprland has no separate maximize action; it is fullscreen mode 1.
hl.bind("ALT + F", hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" }))
-- Noctalia owns the lock surface; a second request while locked is a no-op.
hl.bind(mainMod .. " + L", hl.dsp.exec_cmd(ipc .. "session lock"))

-- Focus (Arrows)
hl.bind(mainMod .. " + Left", hl.dsp.focus({ direction = "l" }))
hl.bind(mainMod .. " + Right", hl.dsp.focus({ direction = "r" }))
hl.bind(mainMod .. " + Up", hl.dsp.focus({ direction = "u" }))
hl.bind(mainMod .. " + Down", hl.dsp.focus({ direction = "d" }))

-- Window layout
-- Pseudo keeps the focused window at its tile size while the other windows
-- fill the rest; togglesplit changes the dwindle split direction; a group
-- stacks windows like tabs and SUPER + Tab switches inside one.
hl.bind(mainMod .. " + P", hl.dsp.window.pseudo())
hl.bind(mainMod .. " + J", hl.dsp.layout("togglesplit"))
hl.bind(mainMod .. " + G", hl.dsp.group.toggle())
hl.bind(mainMod .. " + Tab", hl.dsp.group.next())
hl.bind(mainMod .. " + SHIFT + Tab", hl.dsp.group.prev())
-- Pin a floating window so it stays visible on every workspace.
hl.bind(mainMod .. " + SHIFT + P", hl.dsp.window.pin({ action = "toggle" }))

-- Move and resize window
-- Drag a window with SUPER + left click and resize it with SUPER + right click.
hl.bind(mainMod .. " + mouse:272", hl.dsp.window.drag(), { mouse = true })
hl.bind(mainMod .. " + mouse:273", hl.dsp.window.resize(), { mouse = true })
hl.bind(mainMod .. " + SHIFT + Left", hl.dsp.window.move({ direction = "l" }))
hl.bind(mainMod .. " + SHIFT + Right", hl.dsp.window.move({ direction = "r" }))
hl.bind(mainMod .. " + SHIFT + Up", hl.dsp.window.move({ direction = "u" }))
hl.bind(mainMod .. " + SHIFT + Down", hl.dsp.window.move({ direction = "d" }))

-- Workspaces 1-10: keys 1-9 and 0 for workspace 10, SHIFT moves the window.
for i = 1, 10 do
	local key = i % 10
	hl.bind(mainMod .. " + " .. key, hl.dsp.focus({ workspace = i }))
	hl.bind(mainMod .. " + SHIFT + " .. key, hl.dsp.window.move({ workspace = i }))
end

-- Scroll through workspaces with the mouse wheel.
hl.bind(mainMod .. " + mouse_down", hl.dsp.focus({ workspace = "e+1" }))
hl.bind(mainMod .. " + mouse_up", hl.dsp.focus({ workspace = "e-1" }))

-- Scratchpad: a special workspace that toggles over the current one.
hl.bind(mainMod .. " + grave", hl.dsp.workspace.toggle_special("scratchpad"))
hl.bind(mainMod .. " + SHIFT + grave", hl.dsp.window.move({ workspace = "special:scratchpad" }))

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
hl.bind("XF86Tools", hl.dsp.exec_cmd("footclient -e rmpc"))
hl.bind(mainMod .. " + M", hl.dsp.exec_cmd("footclient -e rmpc"))

hl.bind("XF86AudioPlay", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
hl.bind("XF86AudioPause", hl.dsp.exec_cmd("playerctl play-pause"), { locked = true })
hl.bind("XF86AudioNext", hl.dsp.exec_cmd("playerctl next"), { locked = true })
hl.bind("XF86AudioPrev", hl.dsp.exec_cmd("playerctl previous"), { locked = true })
hl.bind("XF86AudioStop", hl.dsp.exec_cmd("playerctl stop"), { locked = true })

-- Switch which player the plain media keys control. playerctld keeps the
-- order; shift/unshift move to the next/previous controllable player. The
-- script names the new player (and starts a stopped playerctld) so the key
-- gives feedback instead of looking dead when only one player is running.
hl.bind(mainMod .. " + XF86AudioNext", hl.dsp.exec_cmd("$HOME/.scripts/player-shift.sh shift"), { locked = true })
hl.bind(mainMod .. " + XF86AudioPrev", hl.dsp.exec_cmd("$HOME/.scripts/player-shift.sh unshift"), { locked = true })

-- Noctalia UI & Hardware Controls
hl.bind(mainMod .. " + Space", hl.dsp.exec_cmd(ipc .. "panel-toggle launcher"))
hl.bind(mainMod .. " + S", hl.dsp.exec_cmd(ipc .. "panel-toggle control-center"))
hl.bind(mainMod .. " + comma", hl.dsp.exec_cmd(ipc .. "settings-toggle"))
hl.bind("ALT + Tab", hl.dsp.exec_cmd(ipc .. "window-switcher hold"))
hl.bind("ALT + SHIFT + Tab", hl.dsp.exec_cmd(ipc .. "window-switcher hold reverse"))

-- Volume and brightness stay available on the lock screen and repeat while
-- held. Mute is locked but not repeating, or holding it would toggle rapidly.
hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd(ipc .. "volume-up"), { locked = true, repeating = true })
hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd(ipc .. "volume-down"), { locked = true, repeating = true })
hl.bind("XF86AudioMute", hl.dsp.exec_cmd(ipc .. "volume-mute"), { locked = true })
hl.bind("XF86MonBrightnessUp", hl.dsp.exec_cmd(ipc .. "brightness-up"), { locked = true, repeating = true })
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd(ipc .. "brightness-down"), { locked = true, repeating = true })

-- Microphone mute and gain follow the push-to-talk rule: not `locked`, so a
-- passer-by cannot unmute the microphone on the lock screen.
hl.bind(
	mainMod .. " + XF86AudioMute",
	hl.dsp.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ toggle")
)
hl.bind(
	mainMod .. " + XF86AudioRaiseVolume",
	hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SOURCE@ 5%+"),
	{ repeating = true }
)
hl.bind(
	mainMod .. " + XF86AudioLowerVolume",
	hl.dsp.exec_cmd("wpctl set-volume @DEFAULT_AUDIO_SOURCE@ 5%-"),
	{ repeating = true }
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

-- Ignore maximize requests from all apps (Hyprland's shipped example rule).
-- Hyprland tells Wayland clients they are maximized so they drop their
-- client-side decorations; the app echoes set_maximized back, and without
-- this rule the echo arrives just after the window's first geometry, maximizes
-- it, and discards its size or float rule. A fixed-size dialog then draws its
-- own size in the top-left of a monitor-sized box and the rest is empty.
hl.window_rule({
	name = "suppress-maximize-events",
	match = { class = ".*" },
	suppress_event = "maximize",
})

-- Fix dragging and focus issues with XWayland's unmanaged drag windows, which
-- have an empty class and title (Hyprland's shipped example rule).
hl.window_rule({
	name = "fix-xwayland-drags",
	match = {
		class = "^$",
		title = "^$",
		xwayland = true,
		float = true,
		fullscreen = false,
		pin = false,
	},
	no_focus = true,
})

-- Dialogs and pickers that belong to another process have no parent window for
-- Hyprland to float them with, so they open tiled. A fixed-size one cannot
-- follow the tile: the app draws its own size at the top-left and the rest of
-- the tile (or the monitor, when fullscreened) shows the background. The XDG
-- portal file chooser and screen-share picker, and any xdg-dialog-v1 modal
-- prompt, are floated and centred here instead. `fullscreen_state = "0 0"`
-- and the fullscreen suppression stop a client request from opening them
-- maximized or fullscreen, where they show the same top-left artifact.
hl.window_rule({
	name = "float-portals",
	match = { class = "^(xdg-desktop-portal-gtk|hyprland-share-picker)$" },
	float = true,
	center = true,
	fullscreen_state = "0 0",
	suppress_event = "fullscreen",
})

hl.window_rule({
	name = "float-modals",
	match = { modal = true },
	float = true,
	center = true,
	fullscreen_state = "0 0",
	suppress_event = "fullscreen",
})

-- hyprpolkitagent's password dialog is a floating window with app class
-- "hyprpolkitagent". With the default input.follow_mouse = 1, moving the cursor
-- onto another window refocuses that window, so the password would go to the
-- window behind the prompt. stay_focused holds keyboard focus on the dialog
-- while it is visible; closing or cancelling it releases focus. Float and
-- centre it as well, since the class alone does not guarantee a float hint.
hl.window_rule({
	match = { class = "^hyprpolkitagent$" },
	stay_focused = true,
	float = true,
	center = true,
	fullscreen_state = "0 0",
	suppress_event = "fullscreen",
})

hl.window_rule({
	match = { class = "^dev\\.noctalia\\.Noctalia$" },
	float = true,
	center = true,
	size = "monitor_w*0.5625 monitor_h*0.85",
	fullscreen_state = "0 0",
})

-- Faugus Launcher is a floating launcher; keep it floating now that the patch
-- in modules/gaming/default.nix makes its List window resizable.
hl.window_rule({
	match = { class = "^io\\.github\\.Faugus\\.faugus-launcher$" },
	float = true,
	center = true,
	fullscreen_state = "0 0",
})

-- Noctalia's layers open and close without the animation. Blur stays off for
-- them: each blurred toast makes the compositor redraw more work, which shows
-- up as a hitch over a fullscreen game even when the game's FPS is unchanged.
local noctalia_layer = "^noctalia-(bar-.+|notification|dock|panel|attached-panel|osd|window-switcher)$"

hl.layer_rule({
	name = "noctalia-no-anim",
	match = {
		namespace = noctalia_layer,
	},
	no_anim = true,
})

-- Gamescope rule for low-latency integer scaling. `immediate` only takes
-- effect with general.allow_tearing enabled above.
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
