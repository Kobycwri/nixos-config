# Desktop notes

Background moved out of `modules/desktop/*.nix`, including `session.nix`,
`shell.nix` and the old home-manager modules.

## Stack

Audio is PipeWire/WirePlumber (`audio.nix`), theming is stylix
(`stylix.nix` + `themes.nix`), the session tools and scripts are `session.nix`,
and Hyprland is both the system compositor and the user session (`hyprland.nix`
+ `hyprland.lua`). `hyprland.nix` imports `themes.nix` and `session.nix`
because its config uses them; the top bar, side peek, notifications, launcher,
lock, idle timer, wallpaper and clipboard history are the separate `shell.nix`
feature.
Feature user blocks attach to `home-manager.users.${config.primaryUser}`.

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
- `image = ./wallpaper.png`: the wallpaper wbg draws and hyprlock blurs.
  It is the default image the old Noctalia shell showed, resized from
  3840x2160 to 1920x1080 to keep the repository copy small; replace it to
  change the background.
- The palette is vendored rather than taken from `pkgs.base16-schemes`:
  `"${pkgs.base16-schemes}/..."` is a store-path string read with
  `builtins.readFile`, so evaluating the palette would realise a derivation
  (import-from-derivation). On a cold CI runner `nix flake check --no-build`
  refuses that; a path literal is read as plain source, with no build.
- `enableReleaseChecks = false`: stylix compares itself against the
  home-manager it sees, and the flake pins home-manager independently of
  stylix's own pin, so the check fires on every evaluation even though the two
  are compatible.
- `targets.qt.enable = false` (top level and home block): Quickshell was the
  only Qt app. Turning the target off keeps `qt5ct`, `qt6ct`, the Kvantum style
  plugins and `stylix-kde-theme` out of the profile; turn it back on in both
  places if a Qt app needs the palette.
- The home-manager block disables the unused `river` target (its option was
  renamed and would warn), the MangoHud font override (the gaming base uses real
  pixel sizes), the Waybar target (its CSS lives in `shell.nix`) and the Qt
  target.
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
  `modules/desktop/hyprland.nix` as `polkit-gnome.service` (no longer spawned by
  `hyprland.lua`). Its `ExecStartPre` stops a leftover `hyprpolkitagent` from a
  session that started before the switch, so the new agent can register without
  a relogin. Terminal commands keep prompts in the terminal: systemd tools via
  the `pkttyagent` wrapper, pkexec via the patched polkit package in
  `modules/core/users.nix`. That patch only changes pkexec's terminal agent
  choice (and only when there is a controlling tty), so GUI-launched prompts
  still go to `polkit-gnome`.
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
- The lock screen and idle timer are hyprlock and hypridle from `shell.nix`;
  `security.pam.services.hyprlock` (also in `shell.nix`) gives hyprlock PAM
  authentication.

User side (the `home-manager.users.${config.primaryUser}` block in the same file):

- `wayland.systemd.target = "hyprland-session.target"`: Hyprland creates that
  target; user units (waybar, side-peek, mako, wallpaper, hypridle,
  polkit-gnome) must start after the compositor, not just after login.
- `wayland.windowManager.hyprland`: `package = null` and `portalPackage = null`
  so the profile uses the system compositor/portal instead of a second copy;
  `configType = "lua"` hands `hyprland.lua` to Hyprland as its whole config
  (read as an opaque string, hence the `lua` flake check).
- `systemd.variables`: `PROTON_ENABLE_WAYLAND` only reaches apps Hyprland
  spawns directly. Apps launched as systemd user services see only variables
  imported at session start, so the list adds it alongside home-manager's
  defaults.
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
- `misc.focus_on_activate = true`: an app that asks for focus through
  xdg-activation (a tray icon click, for example) gets the focused window
  instead of only an urgent marker.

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
  current brightness and temperature plus a bar for the brightness (the
  freedesktop `value` hint, drawn by mako).
- `services.playerctld.enable = true`: keep the MPRIS daemon resident so media
  keys target the last-active player; playerctl 2.4.1 can crash while a player
  appears or vanishes, so the unit gets `Restart = "on-failure"`,
  `RestartSec = "2s"`. `now-playing.service` (same block) runs
  `now-playing.sh`, which follows MPD only (`playerctl --player=mpd`) and sends
  one replaced, compact 300 px wide top-centre mako toast below the bar (up to
  104 px high) with a 48 px cover, an 11 pt bold title clipped to 42
  characters and an 11 pt `artist — album` clipped to 24 characters, with no
  countdown bar or time label when a new MPD track starts playing.
  Pause/resume of the same track stays quiet and updates the Waybar label
  instead; a stop clears the state and lets a replay notify again; videos
  never trigger a toast. It writes status,
  artist, album, title, decoded cover path and the bar JSON to
  `$XDG_RUNTIME_DIR/now-playing/`; `side-peek.sh` reads the state for the hover
  card and `bar-status.sh music` reads `bar.json` (falling back to `playerctl`)
  for the bar label. The unit sets `PATH` to the home profile and system
  profile because systemd user units start without the session PATH, and
  restarts when `now-playing.sh` changes.
- `xdg.mimeApps.defaultApplications."inode/directory"` opens Luciole (folders
  from faugus's "Open game location"); the `yazi-directory` desktop entry opens
  Yazi in a foot window and stays as a fallback. `mimeapps.list` has
  `force = true` so an app rewrite cannot stop a switch.
- Scripts in `modules/desktop/scripts/` are linked to `~/.scripts`: the
  screenshots (`screenshot-*.sh`), the game recorder (`gsr-*.sh`), the gamma
  and volume helpers (`gammarelay.sh`, `volume.sh`), `player-shift.sh`, the
  clipboard history (`clipboard-history.sh`), the session menu
  (`power-menu.sh`), the Waybar status helper (`bar-status.sh`), the remaining-time
  and media-key OSD (`media-osd.sh`), the side-peek card (`side-peek.sh`), the
  fallback cover art (`music-note.png`) and the MPD song-change toast/state
  writer (`now-playing.sh`). Their behaviour is in `docs/scripts.md`.

## Desktop shell parts (`modules/desktop/shell.nix`)

Separate programs replace the old Noctalia shell. Each has its own Home
Manager module; the system side is only `security.pam.services.hyprlock`.

- **Waybar** (`programs.waybar`, `waybar.service` from the home-manager
  module): GTK top bar on the top layer, 40 px high, full width, no rounding;
  the CSS is in `shell.nix` (Stylix's `waybar` target is disabled). Left:
  workspaces 1-10 sorted by id (numbers; non-empty workspaces have a subtle
  `base02` background highlight and no extra text, active is a filled mauve
  block, urgent is rose, empty is transparent and dim, hover uses `base03`;
  click activates the workspace) and an MPD-only now-playing label
  (`custom/mpris`, fed by `bar-status.sh music` from
  `$XDG_RUNTIME_DIR/now-playing/bar.json`, with a direct `playerctl` query when
  the file is missing or its text is empty). It shows
  ` title - artist - album [position/length]` while playing and ` …` while
  paused (Nerd Font play and pause icons from the bar font, so their advance
  widths match and the text does not shift), truncates metadata to 40
  characters safely for UTF-8 before the time
  so the length always stays visible, clamps position to length and clears on
  stop. `now-playing.sh` signals Waybar 8 after each metadata or status change
  and the module has no poll interval; the JSON text is Pango-escaped so titles
  with `&` or `<` render. Click toggles play/pause, middle previous, right next;
  video players never appear here. Centre: larger clock (`HH:MM`, 16 pt, date
  in the tooltip). Right: VPN (`VPN <profile>` when the `wg-quick-proton` unit
  is up, `VPN on` without a marked profile, dim `VPN off` otherwise; click runs
  `protonvpn.sh switch`, polled every 30 s), `CPU n%` and `RAM n%` (custom
  modules running `bar-status.sh cpu` and `bar-status.sh ram` every 10 s; a
  click runs `cpu-click` or `ram-click` and sends a notification instead of a
  hover tooltip), default-sink volume (click opens `wiremix` in a foot window,
  middle click mutes, wheel changes the volume by 5%; `Muted` when muted), the
  do-not-disturb bell (16 pt; left click toggles mako's `do-not-disturb` mode,
  right click runs `makoctl restore`; click refreshes it and SUPER+N signals
  Waybar 9, no poll) and the system tray (24 px icons; left click activates,
  right click opens the tray context menu). The right-side modules use 12 pt
  text and the VPN, CPU, RAM and DND modules disable hover tooltips.
  `bar-status.sh vpn|dnd|music|cpu|ram|cpu-click|ram-click` prints one line of
  JSON for the status modules and sends the click detail notifications. The
  CPU click notification shows CPU usage and temperature plus GPU usage and
  temperature; the RAM click notification shows used/total RAM and used/total
  VRAM. `nvidia-smi` runs only on a click, tries `nvidia-smi`,
  `/run/current-system/sw/bin/nvidia-smi`,
  `/run/opengl-driver/bin/nvidia-smi` and
  `/run/booted-system/sw/bin/nvidia-smi` with a 2 s timeout, and has no cache
  file. It accepts decimals (driver 620 prints a decimal temperature such as
  `50.57`) and parses each field on its own, so one `[N/A]` field does not
  discard the others. `now-playing.service` and the Waybar unit carry `X-Restart-Triggers`
  for the script/config store paths, so a switch restarts them and picks up a
  new writer or custom module. Quickshell was measured by the user at
  about 300 MB RSS; Waybar replaces it to cut runtime memory, but its RSS was
  not measured in the agent sandbox (check `ps -o rss= -C waybar`). The two
  package closures are similar (about 1000 MiB for Waybar vs 1023 MiB for
  Quickshell, both share a large GTK/Qt base); Quickshell and the Stylix Qt
  target are gone, which also drops the Qt-only tools (upper bound about
  829 MiB together).
- **Side peek** (`side-peek` package built from `side-peek.c` and
  `side-peek.service`): a 6x200 px transparent layer-shell strip at the right
  edge, vertically centred, with no exclusive zone and no keyboard input. The
  daemon runs `side-peek.sh show` when the pointer enters the strip and `hide`
  when it leaves. `show` reads
  `$XDG_RUNTIME_DIR/now-playing/{status,title,artist,art}` (written by
  `now-playing.sh`), uses the cover if it exists or `music-note.png`, sends one
  `notify-send -a Peek -p -i <cover> <title> <artist>` and remembers the
  notification ID; `hide` runs `makoctl dismiss -h -n <id>`, so the card never
  enters notification history. The `[app-name=Peek]` mako card is 248x360 at
  `center-right` with a 12 px margin: its   width is the 224 px cover plus 12 px
  padding on each side, so the 12 pt title and artist are centred under the art
  and fit inside the card, with no timeout and a DND override
  (`invisible = false`). A
  stopped or empty state shows `Nothing playing` with the note icon. The strip
  has no click binding, so moving off the strip hides the card as intended and
  a click does nothing; adding a click action would need the card to stay
  visible after the strip is left. For the left edge,
  change the service argument `right` to `left` and the mako anchor to
  `center-left`.
- **mako** (`services.mako`): normal toasts at the top right on the overlay
  layer, 380 px wide, flat, below the 40 px bar (`anchor = "top-right"`,
  `margin = "48,8,8,8"`), 14 pt Noto Sans text, right-aligned, the icon capped
  at 40 px, a 5 s default timeout, actions enabled (the recorder's "Play in
  mpv" button), and a local patch (`mako-timeout.patch`, built with
  `localBuild`) because mako 1.11 has neither a timeout countdown nor hover
  pause. The patch adds the `%r` format specifier, which renders the remaining
  time as a small `Ns left` label, and draws the notification timeout as an
  OSD-style progress fill (`progress-color`) behind the card. The fill is full
  at the start and drains from the left by the fraction of time left: the
  remaining part stays pinned to the right edge and shrinks, so it never
  shifts. The patch also stops mako from centring top-icon text twice, so the
  `Peek` title and artist sit centred under the art at any text length. A `%r`
  toast redraws once a second, and the patch adds `pause-on-hover` (the timer
  stops while the pointer is over the notification hotspot and continues on
  leave). Normal toasts use 14 pt text,
  `<b>%s</b>\n%b\n%r` and pause on hover; `mako.service` runs the patched
  package and restarts when the mako config changes. Change `anchor` in
  `shell.nix` to move normal toasts; the special toasts below set their own
  anchor. Stylix's `mako` target sets the colours and `Noto Sans 11`, and
  `shell.nix` overrides the font and progress colour with `mkForce` (a
  higher-priority Nix definition, needed because Stylix also defines the
  option). Criteria sections restyle special toasts:
  `[app-name="Now playing"]` is a 300 px wide popup (up to 104 px high; a
  normal title shrinks to about 85 px) at the top centre below the bar
  (`anchor = "top-center"`, margin 48) with a 48 px cover on the left
  (`icons = true`, `icon-location = "left"`), a mauve 2 px border, 8 px
  padding, 11 pt Noto Sans text centred horizontally, a 3 s timeout, a bold
  title clipped to 42 characters and `artist — album` clipped to 24
  characters, with no countdown bar or time label (the quotes around the
  criteria value are required because the name has a space);
  `[app-name=Peek]` is the side-peek cover card described above;
  `[app-name=OSD]` is a small 260x48 bottom-centre popup with no icon, a
  progress bar (the freedesktop `value` hint, 0-100) and a 1.2 s timeout; its
  progress colour is opaque dark `base07` (`#524f67`) so the light text keeps
  its contrast when the bar is full, and `pause-on-hover = false` keeps the OSD
  expiring while the pointer is over it. `volume.sh` (speaker and microphone),
  `gammarelay.sh` and `media-osd.sh` share the OSD app name and one notification
  ID slot, so a new key press replaces the last OSD. A `[mode=do-not-disturb]`
  section sets `invisible = true`, with `[mode=do-not-disturb app-name=Peek]
  invisible = false` keeping the hover card visible; `makoctl mode -t
  do-not-disturb` toggles it (top bar bell and SUPER+N) and `makoctl restore`
  shows the last dismissed toast. `now-playing.sh` sends the MPD-only
  song-change toast with the cover (or `music-note.png`) and `artist — album`
  in the body; the side peek shows the same cover card. The old Noctalia toast
  style, icon tint and full notification history panel are gone.
  `services.mako` ships no systemd unit, so the module adds `mako.service`.
  Steam's desktop notifications are separate bottom-right Steam windows, not
  mako; putting mako toasts at the top right keeps the two apart. Steam's
  in-game overlay notices are still drawn by Steam and may overlap a mako
  toast (both are on the overlay layer). Dunst is not used: it has a built-in
  `pause_on_mouse_over`, but no countdown format specifier or timeout
  progress bar, so mako stays with the local patch.
- **fuzzel** (`programs.fuzzel`): launcher on SUPER+Space on the overlay
  layer. Stylix's `fuzzel` target sets font, colours and icon theme. The same
  `--dmenu` picker serves the Proton VPN entry and bar VPN indicator
  (`protonvpn.sh switch`), the session menu (`power-menu.sh`) and clipboard
  history (`clipboard-history.sh`). The old Noctalia `/vpn` launcher prefix
  (which called `protonvpn.nix`) is gone; the Proton VPN app entry and the top
  bar VPN indicator replace it.
- **cliphist** (`services.cliphist`): stores copied text and images in
  `cliphist.service` and `cliphist-images.service` (both start with the
  Wayland session, 500 items, 10 duplicate lookups). `clipboard-history.sh`
  lists entries in fuzzel with only the preview column shown
  (`--with-nth=2`), returns the picked entry by input index (`--index`) and
  decodes it with `wl-copy`; image entries keep their MIME type from the
  preview (`png`, `jpeg`, `gif`, `webp`, `bmp`). SUPER+SHIFT+V opens it;
  SUPER+V stays the floating-window toggle.
- **Session menu** (`power-menu.sh`, SUPER+S): fuzzel list with Lock screen
  (`pidof hyprlock || hyprlock --grace 3`), Suspend and Reboot/Power off via
  `systemctl`, and Log out via `hyprctl dispatch exit`. SUPER+S used to open
  the Noctalia control centre.
- **No window picker**: ALT+Tab and ALT+SHIFT+Tab are unbound; SUPER+Tab
  still cycles a window group.
- **Volume, microphone and media OSD**: the XF86 volume keys run `volume.sh`,
  which changes the default sink with `wpctl` and sends the `OSD` mako toast
  (`Volume 40%`, or `Muted` with an empty bar). The microphone keys
  (`XF86AudioMicMute` and the SUPER+volume combinations) run `volume.sh
  mic-mute/mic-up/mic-down`, which target the default source and show `Mic
  40%` or `Mic muted`. The brightness keys run `gammarelay.sh` with the same
  OSD app name and slot. `swayosd` is gone: its GTK4 server used about 180 MB
  RSS for a volume popup. The media keys run `media-osd.sh` with the
  `play-pause`, `next`, `previous` or `stop` action; it runs `playerctl` and
  then shows the remaining time (`M:SS left` or `H:MM:SS left`) and elapsed
  progress of the active video or song. SUPER+I runs `media-osd.sh` with no
  action to show the remaining time without changing playback.
- **hyprlock** (`programs.hyprlock`): lock screen with a centred 300x50 input
  field, no rounding, cursor hidden. Stylix's `hyprlock` target sets the
  wallpaper background and input-field colours. SUPER+L and hypridle run
  `pidof hyprlock || hyprlock --grace 3`, so a second request does nothing and
  three passwordless seconds remain, as with Noctalia.
- **hypridle** (`services.hypridle`): lock after 300 s idle, screens off after
  600 s (`hyprctl dispatch dpms off`, restored by `on-resume`), and
  `loginctl lock-session` before sleep; hypridle listens to logind's Lock
  signal and runs `lock_cmd` on it. Commands name their store paths because
  the user unit starts without the session PATH. `hypridle.service` starts on
  `hyprland-session.target`.
- **wbg** (`systemd.user.services.wallpaper`): draws `stylix.image` on all
  monitors as `wbg -s <image>` in `wallpaper.service`. The stylix `hyprpaper`
  target is disabled in `stylix.nix`; wbg is a small static wallpaper client
  (31 closure paths vs hyprpaper's 140) and shares no Hyprland graphics stack.
- **Polkit agent** (`polkit-gnome`): `polkit-gnome.service` from
  `hyprland.nix` answers GUI authentication prompts; `hyprland.lua` no longer
  spawns the agent and floats/centres its dialog by app class
  `polkit-gnome-authentication-agent-1`. The unit's `ExecStartPre` stops a
  leftover `hyprpolkitagent`, so live switches do not leave the new agent
  blocked. It costs 94 closure paths (277 MiB) against hyprpolkitagent's 141
  (430 MiB).
- Hardware brightness keys: the TV has no hardware backlight, so
  `XF86MonBrightnessUp/Down` call `gammarelay.sh bright/dim` like SUPER+F5/F6
  instead of a backlight tool.
- Gone with Noctalia: the full control centre and settings window (SUPER+,),
  the bar's unread-notification widget, a browsable notification history
  (only mako's `restore` of the last dismissed toast remains), thumbnail
  window previews and the ALT+Tab window picker, the `/vpn` launcher prefix
  and launching apps as systemd services. Clipboard history, do-not-disturb,
  a session menu, the volume/brightness OSD and the VPN indicator are provided
  by the scripts above. The `wl-paste -t image/png | swappy -f -` bind still
  edits a clipboard image.
