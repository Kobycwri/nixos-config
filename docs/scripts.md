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
- `modules/desktop/scripts/` holds: `gammarelay.sh`, `gsr-clip.sh`,
  `gsr-common.sh`, `gsr-toggle.sh`, `player-shift.sh`, `screenshot-common.sh`,
  `screenshot-full.sh`, `screenshot-region-body.sh`, `screenshot-region.sh` and
  `screenshot-window.sh`.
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
is not used: it sets a null selection, which Noctalia's clipboard service
treats as a closed source and restores the previous clipboard (the old
screenshot) from its backup; a live empty-text selection is never restored.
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
a notification shows the current brightness and temperature after each press,
replacing the previous one. The lock in `$XDG_RUNTIME_DIR` keeps repeated key
presses in order.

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
`list` prints the profile names to the Noctalia dmenu provider (plus
`disconnect` while the tunnel is up, and a `connected` description on the
active profile); `connect` copies the chosen profile over
`/etc/wireguard/proton.conf` and starts `wg-quick-proton`, stopping the old
unit first and restoring the old config and tunnel if the new one fails to
start; `disconnect` stops the unit and removes the marker; `switch` lists the
same lines in `noctalia dmenu` and connects to the choice. Root work re-runs
the script with `run0`, while the unprivileged parent sends the notification
and keeps the marker (`/run/protonvpn-active`, profile name only) readable for
the launcher list. `PROTONVPN_DIR`, `PROTONVPN_CONF` and `PROTONVPN_ACTIVE`
override the paths for `scripts/test-scripts.sh`.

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
