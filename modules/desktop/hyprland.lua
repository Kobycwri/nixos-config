-- Hyprland's whole config: loaded verbatim by modules/desktop/hyprland.nix
-- (configType = "lua") and checked for syntax by the `lua` check in flake.nix.
-- The scripts under $HOME/.scripts are linked there by their feature modules.
-- Reload after editing with `hyprctl reload`.
--
-- Sections: 1 output, 2 general config, 3 workspaces, 4 autostart,
-- 5 keybinds, 6 window/layer rules.

local mainMod = "SUPER"

-- The one output every rule below names. modules/desktop/scripts/gsr-common.sh records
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
		-- No rounding, shadows or blur: each is an extra pass over the 4K
		-- desktop and none is used here.
		rounding = 0,
		shadow = {
			enabled = false,
		},
		blur = {
			enabled = false,
		},
	},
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
		-- The TV is a Samsung KU (8-bit panel, no wide colour gamut), so its
		-- HDR mode only raises the backlight. Turn automatic HDR off: SDR video
		-- stays SDR, and mpv tone-maps real HDR files to SDR.
		cm_auto_hdr = 0,
	},

	misc = {
		disable_hyprland_logo = true,
		disable_splash_rendering = true,
		-- Do not load Hyprland's bundled wallpapers (0 and 1 both disable
		-- them); wbg draws the desktop background here.
		force_default_wallpaper = 0,
		-- Tray icons and other apps activate windows through xdg-activation;
		-- without this Hyprland marks the window urgent instead of focusing it.
		focus_on_activate = true,
	},

	-- Do not open Hyprland's update-news or donation popups.
	ecosystem = {
		no_update_news = true,
		no_donation_nag = true,
	},

	-- XWayland cannot do fractional scaling: X11 clients draw at the logical
	-- 2560x1440 and Hyprland upscales them to the 4K output. That is a little
	-- soft, but much lighter for X11 apps such as Steam than drawing at full
	-- 4K (zero scaling). Wayland apps scale natively.
	xwayland = {
		force_zero_scaling = false,
	},
})

-- 3. Workspaces (persistent, named with Nerd Font glyphs; the top bar shows the numbers)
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

-- 4. Autostart (muting the mic). The top bar, side peek, notifications, lock,
-- idle timer, wallpaper and polkit agent are systemd user units from
-- modules/desktop/shell.nix and modules/desktop/hyprland.nix, so they start
-- after the compositor and not here; the keybinds below call their programs
-- directly. The Foot server also runs as a systemd user unit started by the
-- session target (modules/desktop/session.nix); the terminal keybinds below use
-- footclient to open windows in it. polkit-gnome answers polkit prompts for GUI
-- apps (partition tools, some Flatpak/Steam actions). Terminal commands prompt
-- in the terminal instead: systemd tools (run0, the sudo shim, systemctl, ...)
-- through the pkttyagent wrapper in modules/core/home.nix, and pkexec through
-- the patched package in modules/core/users.nix.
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
	hl.exec_cmd("wpctl set-mute @DEFAULT_AUDIO_SOURCE@ 1")
end)

-- 5. Keybinds
-- Apps & Session
hl.bind(mainMod .. " + Return", hl.dsp.exec_cmd("footclient"))
hl.bind(mainMod .. " + B", hl.dsp.exec_cmd("librewolf"))
hl.bind(mainMod .. " + E", hl.dsp.exec_cmd("luciole"))
hl.bind(mainMod .. " + BackSpace", hl.dsp.window.close())
hl.bind(mainMod .. " + SHIFT + M", hl.dsp.exit())
hl.bind(mainMod .. " + V", hl.dsp.window.float({ action = "toggle" }))
hl.bind(mainMod .. " + F", hl.dsp.window.fullscreen({ action = "toggle" }))
-- ALT + F maximises: the window fills the screen and keeps the gaps and
-- border. Hyprland has no separate maximize action; it is fullscreen mode 1.
hl.bind("ALT + F", hl.dsp.window.fullscreen({ mode = "maximized", action = "toggle" }))
-- hyprlock owns the lock surface; pidof keeps a second request from starting
-- a second locker. --grace 3 matches the old 3 s passwordless window.
hl.bind(mainMod .. " + L", hl.dsp.exec_cmd("pidof hyprlock || hyprlock --grace 3"))
-- Session menu: lock, suspend, log out, reboot or power off (SUPER+S was the
-- old control centre key).
hl.bind(mainMod .. " + S", hl.dsp.exec_cmd("$HOME/.scripts/power-menu.sh"))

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

-- Scratchpad: a special workspace that toggles over the current one.
hl.bind(mainMod .. " + grave", hl.dsp.workspace.toggle_special("scratchpad"))
hl.bind(mainMod .. " + SHIFT + grave", hl.dsp.window.move({ workspace = "special:scratchpad" }))

-- Tools & Screenshots
-- Clipboard history picker; SUPER+V already toggles a floating window.
hl.bind(mainMod .. " + SHIFT + V", hl.dsp.exec_cmd("$HOME/.scripts/clipboard-history.sh"))
hl.bind(mainMod .. " + Insert", hl.dsp.exec_cmd("wl-paste -t image/png | swappy -f -"))
hl.bind("Print", hl.dsp.exec_cmd("$HOME/.scripts/screenshot-region.sh"))
hl.bind(mainMod .. " + Print", hl.dsp.exec_cmd("$HOME/.scripts/screenshot-window.sh"))
hl.bind("ALT + Print", hl.dsp.exec_cmd("$HOME/.scripts/screenshot-full.sh"))

-- Replay buffer (gpu-screen-recorder). F9 starts or stops it, F10 saves the
-- last 30 s of it. Both scripts talk to the same $XDG_RUNTIME_DIR/gsr.sock, so
-- F10 knows whether F9 has run; settings are in modules/desktop/scripts/gsr-common.sh.
hl.bind(mainMod .. " + F9", hl.dsp.exec_cmd("$HOME/.scripts/gsr-toggle.sh"))
hl.bind(mainMod .. " + F10", hl.dsp.exec_cmd("$HOME/.scripts/gsr-clip.sh"))

-- Keyboard equivalent of the push-to-talk toggle. Not `locked` either, so a
-- passer-by cannot unmute the microphone on the lock screen.
hl.bind("XF86AudioMicMute", hl.dsp.exec_cmd("$HOME/.scripts/volume.sh mic-mute"))

-- Media Keys (Playback)
-- The note key opens the terminal player; the playback keys below stay on
-- playerctl so pressing play never starts a second player. SUPER+M is the
-- keyboard-only equivalent. This keyboard sends XF86Tools for that key, not
-- the XF86AudioMedia / XF86Music most keyboards use. Each playback key also
-- shows the remaining time for the active video or song; SUPER+I shows it
-- without changing playback.
hl.bind("XF86Tools", hl.dsp.exec_cmd("footclient -e rmpc"))
hl.bind(mainMod .. " + M", hl.dsp.exec_cmd("footclient -e rmpc"))
hl.bind(mainMod .. " + I", hl.dsp.exec_cmd("$HOME/.scripts/media-osd.sh"))

hl.bind("XF86AudioPlay", hl.dsp.exec_cmd("$HOME/.scripts/media-osd.sh play-pause"), { locked = true })
hl.bind("XF86AudioPause", hl.dsp.exec_cmd("$HOME/.scripts/media-osd.sh play-pause"), { locked = true })
hl.bind("XF86AudioNext", hl.dsp.exec_cmd("$HOME/.scripts/media-osd.sh next"), { locked = true })
hl.bind("XF86AudioPrev", hl.dsp.exec_cmd("$HOME/.scripts/media-osd.sh previous"), { locked = true })
hl.bind("XF86AudioStop", hl.dsp.exec_cmd("$HOME/.scripts/media-osd.sh stop"), { locked = true })

-- Switch which player the plain media keys control. playerctld keeps the
-- order; shift/unshift move to the next/previous controllable player. The
-- script names the new player (and starts a stopped playerctld) so the key
-- gives feedback instead of looking dead when only one player is running.
hl.bind(mainMod .. " + XF86AudioNext", hl.dsp.exec_cmd("$HOME/.scripts/player-shift.sh shift"), { locked = true })
hl.bind(mainMod .. " + XF86AudioPrev", hl.dsp.exec_cmd("$HOME/.scripts/player-shift.sh unshift"), { locked = true })

-- Launcher and hardware keys. volume.sh shows a small mako volume or
-- microphone OSD; the screen is a TV with no hardware backlight, so the
-- brightness keys use gammarelay.sh like SUPER+F5/F6.
hl.bind(mainMod .. " + Space", hl.dsp.exec_cmd("fuzzel"))
-- Toggle mako's do-not-disturb mode; the top bar bell shows the state and does
-- the same on click. Signal Waybar 9 so the bell updates without polling.
hl.bind(
	mainMod .. " + N",
	hl.dsp.exec_cmd("makoctl mode -t do-not-disturb && (pkill -RTMIN+9 -x .waybar-wrapped || pkill -RTMIN+9 -x waybar || true)")
)

-- Volume stays available on the lock screen and repeats while held. Mute is
-- locked but not repeating, or holding it would toggle rapidly.
hl.bind("XF86AudioRaiseVolume", hl.dsp.exec_cmd("$HOME/.scripts/volume.sh up"), { locked = true, repeating = true })
hl.bind("XF86AudioLowerVolume", hl.dsp.exec_cmd("$HOME/.scripts/volume.sh down"), { locked = true, repeating = true })
hl.bind("XF86AudioMute", hl.dsp.exec_cmd("$HOME/.scripts/volume.sh mute"), { locked = true })
hl.bind("XF86MonBrightnessUp", hl.dsp.exec_cmd("$HOME/.scripts/gammarelay.sh bright"), { locked = true, repeating = true })
hl.bind("XF86MonBrightnessDown", hl.dsp.exec_cmd("$HOME/.scripts/gammarelay.sh dim"), { locked = true, repeating = true })

-- Microphone mute and gain follow the push-to-talk rule: not `locked`, so a
-- passer-by cannot unmute the microphone on the lock screen. volume.sh shows
-- the microphone OSD with the same bar as the speaker OSD.
hl.bind(
	mainMod .. " + XF86AudioMute",
	hl.dsp.exec_cmd("$HOME/.scripts/volume.sh mic-mute")
)
hl.bind(
	mainMod .. " + XF86AudioRaiseVolume",
	hl.dsp.exec_cmd("$HOME/.scripts/volume.sh mic-up"),
	{ repeating = true }
)
hl.bind(
	mainMod .. " + XF86AudioLowerVolume",
	hl.dsp.exec_cmd("$HOME/.scripts/volume.sh mic-down"),
	{ repeating = true }
)

-- Software brightness and colour temperature via wl-gammarelay-rs; the
-- script starts the daemon on demand, caps colour temperature at 6500 K,
-- shows the current values with a brightness bar, and stops it once both are
-- back at default (100% brightness, 6500 K).
hl.bind(
	mainMod .. " + F5",
	hl.dsp.exec_cmd("$HOME/.scripts/gammarelay.sh dim"),
	{ repeating = true }
)
hl.bind(
	mainMod .. " + F6",
	hl.dsp.exec_cmd("$HOME/.scripts/gammarelay.sh bright"),
	{ repeating = true }
)
hl.bind(
	mainMod .. " + SHIFT + F5",
	hl.dsp.exec_cmd("$HOME/.scripts/gammarelay.sh warmer"),
	{ repeating = true }
)
hl.bind(
	mainMod .. " + SHIFT + F6",
	hl.dsp.exec_cmd("$HOME/.scripts/gammarelay.sh cooler"),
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

-- polkit-gnome's password dialog is a floating window with app class
-- "polkit-gnome-authentication-agent-1". With the default input.follow_mouse = 1, moving the cursor
-- onto another window refocuses that window, so the password would go to the
-- window behind the prompt. stay_focused holds keyboard focus on the dialog
-- while it is visible; closing or cancelling it releases focus. Float and
-- centre it as well, since the class alone does not guarantee a float hint.
hl.window_rule({
	match = { class = "^(polkit-gnome|polkit-gnome-authentication-agent-1)$" },
	stay_focused = true,
	float = true,
	center = true,
	fullscreen_state = "0 0",
	suppress_event = "fullscreen",
})

-- Faugus Launcher is a floating launcher; keep it floating.
hl.window_rule({
	match = { class = "^io\\.github\\.Faugus\\.faugus-launcher$" },
	float = true,
	center = true,
	fullscreen_state = "0 0",
})

-- Gamescope windows open fullscreen. Tearing stays off (no `immediate` rule).
hl.window_rule({
	match = { class = "^gamescope$" },
	fullscreen = true,
})
