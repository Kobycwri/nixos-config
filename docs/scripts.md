# Helper script notes

Background moved out of the "User scripts and the Hyprland config" section of
`README.md`. Repository tooling is in `scripts/`; user scripts live beside the
feature that links them: `modules/desktop/scripts/`, `modules/music/scripts/`,
`modules/agents/scripts/`, `modules/gaming/scripts/` and
`hosts/nixos/scripts/`.

## Linking and checks

- Each feature links its own `scripts/*.sh` files to `~/.scripts/<name>` from
  its `home-manager.users.${config.primaryUser}` block:
  `modules/desktop/session.nix`, `modules/music/default.nix`,
  `modules/apps/protonvpn.nix`, `modules/agents/llm.nix`,
  `modules/gaming/autoclicker.nix`; the host's `hosts/nixos/user.nix` links
  `hosts/nixos/scripts/ip-toggle.sh`. Nothing links scripts implicitly, so a
  script only exists on a host that imported its feature.
- To add a script, put it beside the feature module, `git add` it (a flake only
  sees tracked files, so an untracked script silently disappears from the
  profile even though `check.sh` intent-adds it for its own run), `chmod +x` it
  (the store keeps the source mode; `scripts/check.sh` fails without it), link
  it with `home.file`, then reference it by absolute path.
- `scripts/check.sh` checks the executable bit and parses every
  `scripts/*.sh`, `hosts/*/scripts/*.sh` and `modules/*/scripts/*.sh` file. It
  fails when a `$HOME/.scripts/*.sh` path named in `modules/desktop/hyprland.lua`
  has no matching file under `modules/*/scripts/` or `hosts/*/scripts/`: a
  renamed script would leave a keybind that silently does nothing.
- It also fails when the monitor in `modules/desktop/hyprland.lua` and
  `gsr_monitor` in `modules/desktop/scripts/gsr-common.sh` disagree, since the
  recorder would otherwise only report that when F9 is pressed.
- The `lua` check in `flake.nix` runs `Hyprland --verify-config` on every `.lua`
  under `modules/`; only a running session can apply an edit, so
  `scripts/check-session.sh` reloads it and prints `hyprctl configerrors` (host
  only; kept out of `check.sh` so a check never reloads the compositor).
- Shebang rule: `#!/bin/sh` or `#!/usr/bin/env bash` only (`check.sh` rejects
  anything else, because `/bin/bash` does not exist on NixOS).
- `modules/desktop/scripts/` holds: `bar-status.sh`, `clipboard-history.sh`,
  `gammarelay.sh`, `gsr-clip.sh`, `gsr-common.sh`, `gsr-toggle.sh`,
  `media-osd.sh`, `music-note.png`, `now-playing.sh`, `player-shift.sh`,
  `power-menu.sh`, `screenshot-common.sh`, `screenshot-full.sh`,
  `screenshot-region-body.sh`, `screenshot-region.sh`,
  `screenshot-window.sh`, `side-peek.sh` and `volume.sh`.
- `modules/music/scripts/` holds: `blissify-sync.sh`, `music-common.sh`,
  `music-fetch.sh` and `music-retag.sh`.
- `modules/apps/scripts/protonvpn.sh`, `modules/agents/scripts/llm.sh`,
  `modules/gaming/scripts/theclicker-toggle.sh` and
  `hosts/nixos/scripts/ip-toggle.sh` are each linked by their own module or host
  user file.

## Screenshots

`screenshot-common.sh` is sourced by the three screenshot scripts
(`screenshot-region.sh`, `screenshot-window.sh`, `screenshot-full.sh`). It
replaces the clipboard with empty text once a capture starts, so a paste before
the new image is copied cannot send the previous screenshot. `wl-copy --clear`
is not used: it sets a null selection, which a clipboard history can treat as
a closed source and restore the previous clipboard (the old screenshot) from
its backup; a live empty-text selection is never restored.
Each script validates the PNG before copying; `screenshot-window.sh` runs
`grimblast save` and copies the file with `wl-copy` itself, so a failed capture
leaves no image on the clipboard instead of copying an empty one.

`screenshot-region.sh` execs wayfreeze and hands the capture to
`screenshot-region-body.sh`, which the after-freeze shell sources: a
single-quoted `--after-freeze-cmd` is opaque to `sh -n` and shellcheck, a
separate file is not. The region body grabs the selected region as raw PPM
while wayfreeze holds the frame, dismisses the overlay, then runs `pnmtopng`
(from `netpbm`) to encode the PNG and copy it, so the screen is not frozen for
the compression.

## Game screen recorder

`gsr-common.sh` is sourced by `gsr-toggle.sh` (SUPER+F9 starts the replay
buffer) and `gsr-clip.sh` (SUPER+F10 saves a clip out of it). The replay buffer
is 30 s of 1080p60 HEVC (`-r 30`, saved whole by `gsr-clip.sh`), and it records
every application's audio except MPD's "Music Player Daemon" stream, mixed with
the default microphone; the saved-clip notification has a "Play in mpv"
action. The capture settings and their reasons live in `gsr-common.sh`.

## Gamma helper

`gammarelay.sh` drives the software brightness (SUPER+F5/F6) and colour
temperature (SUPER+SHIFT+F5/F6) keys. `wl-gammarelay-rs` is not autostarted:
the script starts it on the first key that changes something (a brightness-up
press at 100% does nothing), retries until the Wayland output is ready, and
stops the daemon once brightness is back at 100% and temperature at 6500 K.
Cooling is capped at 6500 K, so the screen never gets bluer than neutral, and
a small bottom-centre mako OSD shows the current brightness and temperature
after each press, replacing the previous one, with a progress bar for the
brightness (the `value` hint, 0–100, styled by the `app-name=OSD` mako
criteria). The lock in `$XDG_RUNTIME_DIR` keeps repeated key presses in order.

## Desktop shell helpers

The desktop helper scripts are linked by `modules/desktop/session.nix`; the
programs they call come from the other desktop features (`fuzzel`, `mako`,
`hyprlock`, `wireplumber`, `playerctl`).

- `clipboard-history.sh` (SUPER+SHIFT+V) takes `cliphist list`, shows the
  preview column in `fuzzel --dmenu --with-nth=2 --no-sort --index --counter`
  and uses the printed zero-based input index to read the full original line,
  so the stored ID survives. Text entries are copied with `cliphist decode |
  wl-copy`; image previews (`[[ binary data ... png 800x600 ]]`) are decoded
  with `wl-copy --type image/<format>` so an image paste keeps its MIME type.
  An empty history or a cancelled picker exits 0.
- `power-menu.sh` (SUPER+S) shows Lock screen, Suspend, Log out, Reboot and
  Power off in fuzzel. Lock uses `pidof hyprlock || hyprlock --grace 3`,
  Suspend/Reboot/Power off use `systemctl`, and Log out uses `hyprctl dispatch
  exit`.
- `volume.sh` (XF86 volume keys: `up`, `down`, `mute`; microphone keys:
  `mic-up`, `mic-down`, `mic-mute`) changes the default audio sink or default
  source with `wpctl` and reads the level back with `wpctl get-volume`. It
  sends one mako OSD toast (`-a OSD`, `-p -t 1200`, `int:value` 0-100):
  `Volume 40%` or `Muted`, and `Mic 40%` or `Mic muted` with an empty bar. It
  shares `$XDG_RUNTIME_DIR/osd.notification-id` with `gammarelay.sh` and
  `media-osd.sh`, so a new OSD replaces the last one. `swayosd` is gone; its
  GTK4 server used about 180 MB RSS.
- `gammarelay.sh` uses the same `OSD` app name and notification slot for its
  brightness and colour OSD.
- `media-osd.sh` shows the remaining time of the active player (`M:SS left` or
  `H:MM:SS left`) with an elapsed-progress bar in the same OSD. With no
  argument (SUPER+I) it only reads the player and shows the OSD; with
  `play-pause`, `next`, `previous` or `stop` it runs `playerctl` first, so the
  key gives feedback with the new remaining time. `stop` exits without an OSD
  because nothing is left. A stopped or missing player shows `Nothing
  playing`. It reads `playerctld`, so it covers videos and music.
- `bar-status.sh vpn|dnd|music|cpu|ram|cpu-click|ram-click` prints one line of
  Waybar custom-module JSON.
  `vpn` checks `systemctl is-active --quiet wg-quick-proton` and the
  `/run/protonvpn-active` profile marker: `VPN <profile>` (or `VPN on` when
  active without a profile) with class `active`, or `VPN off` with class `off`.
  `dnd` reads `makoctl mode` and returns a bell glyph with class `dnd` or `on`.
  `music` reads the single-line JSON that `now-playing.sh` writes to
  `$XDG_RUNTIME_DIR/now-playing/bar.json`; when the file is missing or its text
  is empty it queries MPD directly with `playerctl`, and prints empty `text`
  when there is no player. `cpu` reads `/proc/stat` and stores the previous
  total/idle counters in `$XDG_RUNTIME_DIR/bar-cpu.state` to show the usage
  since the last poll (the first run uses the boot average). `ram` reads
  `MemTotal` and `MemAvailable` from `/proc/meminfo` (falling back to
  `MemFree + Buffers + Cached`) for its percentage. `cpu-click` and `ram-click`
  show the details in a notification instead of a hover tooltip: CPU usage and
  temperature from the `k10temp`, `zenpower`, `coretemp`, `cpu_thermal` or
  `soc_thermal` hwmon sensor (or `n/a`) plus GPU usage and temperature; RAM
  used/total GiB plus VRAM used/total from `nvidia-smi` (or `n/a`). The click
  query is not cached and tries `nvidia-smi`, `/run/current-system/sw/bin/nvidia-smi`,
  `/run/opengl-driver/bin/nvidia-smi` and
  `/run/booted-system/sw/bin/nvidia-smi` with a 2 s timeout. It accepts decimal
  values (driver 620 prints a decimal temperature such as `50.57`) and parses
  each field on its own, so one unsupported `[N/A]` field leaves the other
  readings visible. The top bar polls
  CPU and RAM every 10 s (text only, no GPU query), VPN every 30 s, the clock
  every 60 s, `custom/mpris` only on Waybar signal 8, and DND only on click or
  Waybar signal 9; the VPN click runs `protonvpn.sh switch`.
- `now-playing.sh` is the ExecStart of `now-playing.service`
  (`modules/desktop/session.nix`). It follows MPD only (`playerctl
  --player=mpd --follow metadata`) with a unit-separator (`\x1f`) format so
  empty fields do not collapse; fields are status, artist, album, title, track
  ID, cover URL and length (`mpris:length`, microseconds), and it also reads
  `playerctl --player=mpd position` for playing/paused lines. It writes status,
  artist, album, title and cover path (`mpris:artUrl` with `file://` and `%20`
  decoded; the file is removed when there is no art) into
  `$XDG_RUNTIME_DIR/now-playing/`, and writes `bar.json` for the bar: text is
  ` title - artist - album [position/length]` (or ` …` when paused; both
  are Nerd Font icons from the bar font with the same advance width, so the
  text does not move when play state changes), with metadata truncated to 40
  characters safely for UTF-8 so the time always stays, position clamped to
  length, and an empty text on stop; `tooltip` has
  the full title, artist/album and playback state/time. Every state update
  signals Waybar (`pkill -RTMIN+8 -x .waybar-wrapped`, falling back to
  `waybar`). When the status is `Playing` and the track ID/artist/album/title
  differ from the last announced MPD track, it runs `notify-send` with
  `-a "Now playing"`, `-p -t 3000 -i <cover>` (the cover file, or the adjacent
  `music-note.png`), summary = title (artist or album if no title), body =
  `artist — album` (whichever exists), and `-r <last-id>` so each toast
  replaces the previous one; the summary and body are clipped to 42 and 24
  UTF-8 characters so the card stays compact. The `[app-name="Now playing"]`
  criteria makes it a 300 px wide top-centre card below the bar (up to 104 px
  high), with an 11 pt bold title and 11 pt artist/album and no countdown bar
  or time label. Normal notifications keep the `%r` seconds label and an
  OSD-style timeout fill that drains from the left.
  Paused lines update the state and bar but send nothing,
  and `Stopped` clears the remembered track and state so a replay notifies
  again. Videos never trigger it.
- `side-peek.sh show|hide` is called by `side-peek.service` when the pointer
  enters or leaves the right-edge strip. `show` reads
  `$XDG_RUNTIME_DIR/now-playing/{status,title,artist,art}`, uses the art file if
  it exists or the adjacent `music-note.png`, dismisses any previous card, sends
  `notify-send -a Peek -p -i <cover> <title> <artist>` (or `Nothing playing`)
  and stores the notification ID in `$XDG_RUNTIME_DIR/side-peek.id`. `hide`
  runs `makoctl dismiss -h -n <id>` so the card is removed from history. The
  `app-name=Peek` criteria in `shell.nix` place it at centre-right with the
  cover on top and centred text.

## Network address toggle

`ip-toggle.sh` switches `enp34s0` between its two static addresses
(`192.168.0.136/22` and `192.168.0.201/22`) in the running system: it writes a
world-readable drop-in under `/run/systemd/network` (networkd runs as the
unprivileged `systemd-network` user, so an unreadable drop-in makes it unmanage
the link and drop the address) and reloads it with `networkctl`, re-running
itself with `run0` for root. It adds the new address while the old one stays,
removes the old one only after the new one is up, and restores the old address
if the switch fails, so a failure does not leave the link with no IPv4 address.
The script and the `ip-toggle` desktop entry that runs it from the app launcher
are host-specific and live under `hosts/nixos/` (`scripts/ip-toggle.sh` and
`user.nix`). The choice lasts until reboot, after which
`hosts/nixos/network.nix` applies again.

## Proton VPN switcher

`protonvpn.sh` manages the profile files in `/etc/wireguard/protonvpn/`.
`list` prints the profile names with a tab-separated description (`connected`
on the active profile, plus `disconnect` while the tunnel is up); `connect`
copies the chosen profile over
`/etc/wireguard/proton.conf` and starts `wg-quick-proton`, stopping the old
unit first and restoring the old config and tunnel if the new one fails to
start; `disconnect` stops the unit and removes the marker; `switch` lists the
same lines in `fuzzel --dmenu --with-nth=1` and connects to the choice. Root
work re-runs the script with `run0`, while the unprivileged parent sends the
notification and keeps the marker (`/run/protonvpn-active`, profile name only)
readable for the launcher list. `PROTONVPN_DIR`, `PROTONVPN_CONF` and
`PROTONVPN_ACTIVE` override the paths for `scripts/test-scripts.sh`.

## Music scripts

`modules/music/scripts/music-common.sh` holds the tag cleaners for
`music-retag.sh` (and the tests). `music-fetch.sh` fetches from
yt-dlp-supported sites, imports into beets and refreshes the blissify analysis;
see `docs/music.md` for the stack and `nixos-music` for the commands.
`blissify-sync.sh` is the timer's ExecStart (initializes the analysis database,
then analyzes new paths). `modules/apps/scripts/protonvpn.sh` is the Proton VPN
profile switcher described above. `modules/agents/scripts/llm.sh` is the local
model launcher (`docs/agents.md`). `player-shift.sh` cycles media keys with a
notification replaced on each press; it ignores `playerctld` itself in the
player count and names the active player from `playerctld`.
`theclicker-toggle.sh` starts and stops the autoclicker (`docs/gaming.md`).
