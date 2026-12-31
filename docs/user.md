# User and app notes

Background moved out of the old `home/` profile and from the feature modules
that hold user settings. The home-manager settings are no longer in a separate
folder: each feature file owns its `home-manager.users.<primaryUser>` block.

## How the user side fits together

- `hosts/nixos/user.nix` sets `primaryUser = "main"` and the host user's
  personal settings. Shared modules read `config.primaryUser`; they never write
  the login name.
- `modules/core/users.nix` declares the `primaryUser` option and creates the
  NixOS account with that name (`wheel`, `gamemode`, nushell shell).
- `modules/core/home.nix` is the base home-manager profile attached to that
  user: XDG folders, `home.stateVersion`, backup files and the `pkttyagent`
  wrapper.
- `hosts/nixos/home-manager.nix` only enables home-manager (`useGlobalPkgs`,
  `useUserPackages`, `extraSpecialArgs`).
- Each feature module adds its own user settings to
  `home-manager.users.${config.primaryUser}` and, when it has scripts, links
  them into `~/.scripts`.

To use another login on a new host, change `primaryUser` in
`hosts/nixos/user.nix`; shared feature modules do not need editing.

## Host user (`hosts/nixos/user.nix`)

- `primaryUser = "main"`.
- Last.fm scrobble account `Kobycwri` for mpdscribble. The username is public,
  so it stays in the repo; the password file path is set by the music module
  (`modules/music/default.nix`).
- The host-specific wired-address toggle: `hosts/nixos/scripts/ip-toggle.sh` is
  linked to `~/.scripts/ip-toggle.sh` and `xdg.desktopEntries.ip-toggle` adds
  the app-launcher entry. Both belong to this machine's `enp34s0` addresses.

## Base profile (`modules/core/home.nix`)

- `xdg.userDirs.enable = true` and `createDirectories = true` write
  `~/.config/user-dirs.dirs` with the standard XDG folders and create missing
  ones (Desktop, Documents, Downloads, Music, Pictures, Projects, Public,
  Templates, Videos); existing directories stay. `user-dirs.dirs.force = true`
  replaces a file that predates these folders instead of stopping activation
  with "would be clobbered".
- `home.stateVersion = "26.05"`.
- `home.backupFileExtension = "backup"`: move an existing real file to
  `<name>.backup` before linking a managed file instead of aborting activation,
  so an app that rewrites its config cannot stop a switch.
- The `pkttyagent` wrapper drops `--fallback` so systemd tools prompt in the
  terminal (see `docs/core.md`).
- The user block of `modules/desktop/stylix.nix` disables the `river`, `waybar`
  and Qt targets and the MangoHud font override; the top-level Qt target is off
  too because no Qt app remains.

## Apps

- **Browsers (`modules/apps/browsers.nix`)**: LibreWolf (default), Chromium and
  Tor Browser. Tor Browser is the self-contained Tor network browser (start it
  from the launcher or `tor-browser`); its closure is about 1.1 GiB, while the
  plain `tor` daemon is much smaller but does not include the hardened
  browser. `xdg.mimeApps` sets `librewolf.desktop` for HTML/XHTML/http/https/about/
  unknown and `xdg.configFile."mimeapps.list".force = true` so an app rewrite
  cannot break a switch. The Roblox handlers live with Nightcap in
  `modules/gaming/games.nix`; `inode/directory` opens Luciole from
  `modules/desktop/session.nix`.
- **Coding (`modules/apps/coding.nix`)**: Zed with every language server,
  formatter and debugger supplied by Nix instead of downloaded at runtime.
  `extraPackages` only reaches Zed's own PATH, so go, python3 and ruff are also
  in `home.packages`. `defaultEditor = true` puts `zeditor --wait` in
  `EDITOR`/`VISUAL`. Extensions (`nix`, `luau`, `lua`) are fetched from Zed's
  marketplace on first launch and are not in `flake.lock`. Node is forced to
  Nix's Node (`node.path`, `node.npm_path`). Nix formatter is alejandra; Luau
  and Lua use stylua on save; `hl` is a global for both Lua servers.
- **CLI (`modules/apps/cli.nix`)**: fastfetch, nvtop, dust, fd, ripgrep (Yazi's
  `/` and `?` search), ouch-rar (`7zz` backs Yazi's archive preview/extract),
  android-tools, bat, lazygit and btop's config (`package = null`; btop comes
  from the system as btop-cuda in `modules/core/default.nix`).
- **Kari (`modules/apps/kari.nix`)**: terminal browser for anime, movies,
  TV, cartoons, live/sports, manga, Stremio and Jellyfin. It installs the
  pinned Linux x86_64 release binary from upstream and opens streams in mpv
  (enabled by `modules/desktop/session.nix`). `yt-dlp` comes from the music
  module; `aria2` is optional for multi-connection downloads and is not
  installed. Run `kari` from a terminal. `kari -u` cannot write to the
  read-only store; bump `version` and `hash` in the module instead.
- **yapfast (`modules/apps/yapfast.nix`)**: patched locally with
  `yapfast-notifications.patch` and `yapfast-hyprland-focus.patch`.
  `yapfast-notifications.patch` shows a desktop notification unless its window
  is focused and that conversation is being read, so another conversation still
  notifies while the window is focused. `yapfast-hyprland-focus.patch` fixes
  the tray icon opening Yapfast on Hyprland: Waybar sends no xdg-activation
  token, Hyprland refuses an untrusted one, and winit's `gain_focus` on an
  existing window leaves it marked urgent (red). The patch skips `gain_focus`
  for a tokenless open on Hyprland and runs `hyprctl dispatch focuswindow
  class:^io\.github\.yapfast\.Yapfast$`, retrying up to ten times (100 ms apart)
  while a new window maps; other Wayland compositors keep `gain_focus` and the
  attention request. It uses `localBuild` (mold + 32 KiB tcache; upstream builds
  bundled AWS-LC with cmake).
- **Proton VPN (`modules/apps/protonvpn.nix`)**: a `wg-quick` WireGuard tunnel
  named `proton` that reads `/etc/wireguard/proton.conf` and does not
  autostart, so boot does not fail before the file exists. Profiles are Proton
  WireGuard `.conf` files under `/etc/wireguard/protonvpn/`; the file name
  without `.conf` is the profile name (`netherlands.conf`, `us.conf`). Only one
  tunnel runs at a time: `protonvpn.sh` stops the current one, copies the
  chosen profile to `/etc/wireguard/proton.conf`, starts `wg-quick-proton`, and
  restores the old config and tunnel if the new one fails to start. The configs
  hold private keys and stay in `/etc` (0600), not in the store. This is the
  light path: the host runs systemd-networkd, so the official Proton app/CLI is
  not installed (it needs NetworkManager and a Python daemon; 686 MiB closure).
  `wireguard-tools` adds 111 MiB and uses the kernel's WireGuard.

  Launcher integration is built in: the **Proton VPN** app entry opens the
  picker (`fuzzel --dmenu`) to choose a profile, plus `disconnect` while
  connected. The top bar's VPN indicator (fed by `bar-status.sh`) shows the
  active profile or `VPN off` and opens the same picker on click. From a
  terminal,
  `~/.scripts/protonvpn.sh connect <name>`,
  `disconnect`, `status` and `switch` do the same; root actions raise a polkit
  prompt through `run0`.

  One-time setup: sign in at https://account.protonvpn.com/downloads, open
  **WireGuard configuration**, pick a server (on the free plan, pick one of
  the free countries), create and download the `.conf`, and repeat for each
  country you want. Put each file under a short profile name:

  ```sh
  sudo install -d -m 755 /etc/wireguard/protonvpn
  sudo install -m 600 ~/Downloads/<file>.conf /etc/wireguard/protonvpn/<name>.conf
  ```

  An older single config at `/etc/wireguard/proton.conf` moves into the
  directory the same way (`sudo mv` it to
  `/etc/wireguard/protonvpn/<name>.conf`). Check the tunnel with
  `systemctl status wg-quick-proton` and `resolvectl status proton`; the
  config's `DNS = 10.2.0.1` is applied through the systemd `resolvconf`
  compatibility command. While connected, `curl -s https://ifconfig.me` shows
  the new address.
- **Desktop session tools** (`modules/desktop/session.nix`): foot, yazi,
  luciole, Wayland helpers, screenshot/recorder scripts and playerctld; details
  in `docs/desktop.md`.
- **Music** (`modules/music/default.nix`) and **Amethyst**
  (`modules/gaming/amethyst.nix`): see `docs/music.md` and `docs/gaming.md`.

## Script linking

Each feature links its own scripts into `~/.scripts/<name>` from its
`home-manager.users.${config.primaryUser}` block:

- `modules/desktop/session.nix`: the desktop and bar helper scripts
  (`volume.sh`, `media-osd.sh`, `bar-status.sh`, `side-peek.sh`,
  `now-playing.sh`, `player-shift.sh`, screenshots, recorder and gamma helper).
- `modules/music/default.nix`: `blissify-sync.sh`, `music-common.sh`,
  `music-fetch.sh`, `music-retag.sh`.
- `modules/apps/protonvpn.nix`: `protonvpn.sh`.
- `modules/agents/llm.nix`: `llm.sh`.
- `modules/gaming/autoclicker.nix`: `theclicker-toggle.sh`.
- `hosts/nixos/user.nix`: `ip-toggle.sh`, which is host-specific.

Add a script beside its feature's module, `git add` it (a flake only sees
tracked files, so an untracked script silently disappears from the profile even
though `check.sh` intent-adds it for its own run), `chmod +x` it (the store
keeps the source mode; `scripts/check.sh` fails without it), link it from the
module's `home.file`, then reference it by absolute path. `*-common.sh` helpers
must be linked too: each script computes `script_dir` from `dirname "$0"`,
which is `~/.scripts` for the profile link, and sources the helper from there.
Non-`.sh` files and subdirectories are left alone.

Hyprland calls scripts by absolute path (`$HOME/.scripts/*.sh`, see
`modules/desktop/hyprland.lua`), so keep the names used there. Scripts must have
the executable bit set: `scripts/check.sh` verifies it and that the shebang is
`#!/bin/sh` or `#!/usr/bin/env bash`. See `docs/scripts.md` for what each
script does.
