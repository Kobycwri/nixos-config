# Desktop notes

Background moved out of `modules/desktop/*.nix`, including `session.nix`,
`noctalia.nix` and the old home-manager modules.

## Stack

Audio is PipeWire/WirePlumber (`audio.nix`), theming is stylix
(`stylix.nix` + `themes.nix`), the session tools and scripts are `session.nix`,
and Hyprland is both the system compositor and the user session (`hyprland.nix`
+ `hyprland.lua`). `hyprland.nix` imports `themes.nix` and `session.nix`
because its config uses them; Noctalia is a separate feature
(`noctalia.nix`). Feature user blocks attach to
`home-manager.users.${config.primaryUser}`.

## Audio (`audio.nix`)

- PipeWire with ALSA (32-bit too) and the PulseAudio compatibility layer;
  `security.rtkit.enable = true`.
- `92-quantum`: the server quantum stays at PipeWire's default 1024 samples
  (~21.3 ms at 48 kHz) to keep audio wakeups low. A game that needs lower
  latency can request it per process (for example `PIPEWIRE_LATENCY=512/48000`
  in its launch options).
- `99-mic-denoise`: RNNoise (Xiph's noise suppressor) runs as a WirePlumber
  smart filter between apps that record from the default microphone and the
  hardware source, so the default input stays the physical mic. The
  default-target filter follows whichever mic is default. The graph is mono
  (stereo mics are downmixed) and needs 48 kHz (PipeWire's default). VAD
  threshold 85 mutes more noise but can cut quiet speech; the plugin author
  suggests 85–95. Apps that explicitly select a raw hardware mic bypass it.
- The C-Media DAC's soft mixer and hardware level are host-specific
  (`hosts/nixos/peripherals.nix`).

## Stylix (`stylix.nix`)

- Base16 palette Rose Pine (`rose-pine.yaml`, vendored next to the file), Rose
  Pine icons, Catppuccin Mocha Mauve cursors (24 px), fonts: JetBrains Mono
  Nerd Font Mono, Noto Sans/Serif, Noto Color Emoji; sizes terminal 11,
  applications 10, popups 11, desktop 10.
- The palette is vendored rather than taken from `pkgs.base16-schemes`:
  `"${pkgs.base16-schemes}/..."` is a store-path string read with
  `builtins.readFile`, so evaluating the palette would realise a derivation
  (import-from-derivation). On a cold CI runner `nix flake check --no-build`
  refuses that; a path literal is read as plain source, with no build.
- `enableReleaseChecks = false`: stylix compares itself against the
  home-manager it sees, and the flake pins home-manager independently of
  stylix's own pin, so the check fires on every evaluation even though the two
  are compatible.
- `targets.qt.enable = true`: stylix auto-enables Qt only when Home Manager is
  driven by NixOS; keep it explicit so the Qt/Kvantum setup is always present.
- The home-manager block disables the unused `river` target (its option was
  renamed and would warn) and the MangoHud font override (the gaming base uses
  real pixel sizes).
- It also links the configured fonts into `~/.local/share/fonts/`:
  `JetBrainsMono/` (all Nerd Font variants), `NotoSans.ttf`, `NotoSerif.ttf`
  and `NotoColorEmoji.ttf`. The links follow their font packages on a switch,
  so an app that saves a font file path (Yapfast, Nightcap) can point at the
  home path instead of a `/nix/store` path that moves on updates.

## Theming extras (`themes.nix`)

NixOS-only: `xdg.icons.fallbackCursorThemes` inherits the stylix cursor so apps
that only look up `default` (Steam/Chromium without Xresources) still find it;
extra `noto-fonts-cjk-sans` (with `~/.local/share/fonts/NotoCJK` linked to it
for the same stable-path reason); console font Lat2-Terminus16 from
`terminus_font`.

## Hyprland (`hyprland.nix` + `hyprland.lua`)

System side:

- `programs.hyprland.enable = true` installs the compositor with XWayland
  enabled (the module default) and the portal backend.
- The polkit daemon is enabled by default; the GUI agent that answers its
  prompts is a per-session program installed by the home block of
  `modules/desktop/hyprland.nix` and started from `modules/desktop/hyprland.lua`.
  Terminal commands keep prompts in the terminal: systemd tools via the
  `pkttyagent` wrapper, pkexec via the patched polkit package in
  `modules/core/users.nix`.
- `NIXOS_OZONE_WL = "1"` tells Electron/Chromium apps to use Wayland.
- `services.gvfs.enable = true`: Luciole uses GVfs for Trash and
  SFTP/SMB/WebDAV mounts; the module also enables FUSE and udisks2, which its
  mount handling relies on.
- XWayland stays on for games and X11-only tools.
- `xdg.portal.config`: Hyprland handles screenshots/screencast, GTK handles
  file pickers and everything else. `common.default = ["gtk"]` covers processes
  started without `XDG_CURRENT_DESKTOP` (systemd user units, anything spawned
  outside the compositor), which would otherwise log "No portal configuration
  file found" before using backend defaults.
- No hyprlock/hypridle: the lock screen and idle timer are Noctalia's.

User side (the `home-manager.users.${config.primaryUser}` block in the same file):

- `wayland.systemd.target = "hyprland-session.target"`: Hyprland creates that
  target; user units (Noctalia) must start after the compositor, not just after
  login.
- `wayland.windowManager.hyprland`: `package = null` and `portalPackage = null`
  so the profile uses the system compositor/portal instead of a second copy;
  `configType = "lua"` hands `hyprland.lua` to Hyprland as its whole config
  (read as an opaque string, hence the `lua` flake check).
- `systemd.variables`: `PROTON_ENABLE_WAYLAND` only reaches apps Hyprland
  spawns directly. Noctalia launches apps as systemd user services, which see
  only variables imported at session start, so the list adds it alongside
  home-manager's defaults.
- `extraConfig`: replaces `@cursor_path@` and `@cursor_size@` in the Lua with
  the stylix cursor file and nominal size, so a theme change cannot leave
  `xsetroot` pointing at a stale path.
- `hyprland.lua` sections: 1 output, 2 general config (XWayland scaling,
  disabled animations, cursor), 3 workspaces, 4 autostart, 5 keybinds,
  6 window/layer rules. The one monitor name is also in `modules/desktop/scripts/gsr-common.sh`
  because a shell script cannot read a Lua local; `scripts/check.sh` fails if they
  disagree.
- `render.cm_auto_hdr = 0`: automatic switching to HDR is off. The TV is a
  Samsung KU (8-bit panel, no wide colour gamut), so its HDR mode only raises the
  backlight. SDR video stays SDR, and mpv tone-maps HDR files to SDR.
- No tearing for gamescope: `hyprland.lua` has no `general.allow_tearing` and
  no `immediate` rule for `gamescope`, so Hyprland cannot flip the gamescope
  window mid-scanout. Gamescope windows still open fullscreen; the cost is a
  little input latency.

## Session tools (`session.nix`)

Terminal, file manager and Wayland helpers used by Hyprland's keybinds and
autostart; `hyprland.nix` imports it.

- System: `programs.gpu-screen-recorder.enable = true` for the replay-buffer
  scripts.
- User packages: `foot` (server enabled so `footclient` windows share the font
  and glyph cache; padding `10x10 center-when-maximized-and-fullscreen`,
  scrollback 10000, pointer hidden while typing; stylix supplies colours/font),
  Yazi (with nushell integration; archive preview via `7zz`), mpv, Luciole
  (default GUI file manager), swappy, libnotify, wl-clipboard, grim, grimblast,
  slurp, wayfreeze, netpbm (`pnmtopng` encodes the region screenshot after
  wayfreeze exits), xrdb and xsetroot (Hyprland's Lua config), wiremix,
  wl-gammarelay-rs and rayburst.
- `wl-gammarelay-rs` is not autostarted: `modules/desktop/scripts/gammarelay.sh`
  starts it on the first SUPER+F5/F6 brightness or SUPER+SHIFT+F5/F6 colour key
  press and stops it when brightness is back at 100% and temperature at 6500 K.
  Cooling is capped at 6500 K, and each press shows a notification with the
  current brightness and temperature.
- `services.playerctld.enable = true`: keep the MPRIS daemon resident so media
  keys target the last-active player; playerctl 2.4.1 can crash while a player
  appears or vanishes, so the unit gets `Restart = "on-failure"`,
  `RestartSec = "2s"`.
- `xdg.mimeApps.defaultApplications."inode/directory"` opens Luciole (folders
  from faugus's "Open game location"); the `yazi-directory` desktop entry opens
  Yazi in a foot window and stays as a fallback. `mimeapps.list` has
  `force = true` so an app rewrite cannot stop a switch.
- Scripts in `modules/desktop/scripts/` are linked to `~/.scripts`:
  screenshots (`screenshot-*.sh`), the game recorder (`gsr-*.sh`), the gamma
  helper (`gammarelay.sh`) and `player-shift.sh`. Their behaviour is in
  `docs/scripts.md`.

## Noctalia (`modules/desktop/noctalia.nix`)

Bar, launcher, control centre, notifications, session lock and idle timer.
Home Manager ships the module, the package comes from this flake's nixpkgs.

- `systemd.enable = true`: without it Noctalia is a bare child process; if it
  dies the session loses the bar, idle timer and lock screen with no restart.
- Ownership note: any `settings` here make home-manager own
  `~/.config/noctalia/config.toml` as an immutable store symlink. The GUI can
  still save at runtime, but the next switch replaces the file (and aborts if
  the GUI left a real file where the symlink belongs — `backupFileExtension`
  in `modules/core/home.nix` backs it up). Declare anything that should survive a
  rebuild here; treat the GUI as read-only for these keys.
- Idle timer replaces hypridle with the same timings: lock after 5 minutes
  (`pre_action_fade_seconds = 0` keeps it immediate), screens off after 10.
  `action` stays native so Noctalia restores monitor power on activity and
  respects inhibitors.
- Lock screen: `lock_before_suspend = true` locks on logind's PrepareForSleep
  (lid close, explicit suspend); `grace_period_seconds = 3` gives three
  passwordless seconds, like hyprlock's `grace = 3`.
- Shell: animations and popup/panel shadows off (fewer repaints, cheaper toasts
  over games); `readline_shortcuts = true` gives Ctrl+A/Ctrl+U-style editing in
  every Noctalia text field; `launch_apps_as_systemd_services = true` runs
  launcher/dock/taskbar apps as transient user services (survive a shell
  restart, own cgroup; works without UWSM because Noctalia is already a unit);
  `clipboard_image_action_command = "swappy -f -"` pipes clipboard images into
  swappy for annotation.
- Notifications: tint app icons (`colorize_icons = true`) and draw toasts above
  fullscreen windows (`layer = "overlay"`; upstream 5.8 made "overlay" default,
  the 5.7.0 default "top" kept them behind fullscreen apps).
- Launcher integration for Proton VPN: `modules/apps/protonvpn.nix` adds a
  `shell.launcher.dmenu.entry.vpn` provider (prefix `/vpn`, runs
  `protonvpn.sh list`) and a `Proton VPN` desktop entry whose `switch` command
  opens Noctalia's `noctalia dmenu` picker.
- Workspaces: Hyprland names them with Nerd Font glyphs; the bar shows their
  numbers instead (`label_source = "id"`, `max_label_chars = 6`) in
  JetBrainsMono Nerd Font Mono. Regular style gives the active pill a larger
  minimum width (2.2 vs 1.0) so switching moved labels by a few pixels;
  matching `active_pill_size` and `inactive_pill_size` at 1.0 keeps every pill
  the same width. `scale = 1.2` makes the labels and pills 20% larger than the
  default; `font_scale` stays at 1.0.
