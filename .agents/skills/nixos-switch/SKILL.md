---
name: nixos-switch
description: >
  Apply this flake to the running system and verify the switched state. Use only
  when the user asks to switch, rebuild, apply or test the config live; and when
  a change can only be confirmed in a real session (a systemd unit, the login
  shell, /etc/shells, a nushell startup).
---

# Switching, and proving it worked

**Ask before applying.** A switch changes the running machine and is not
reversible with `git`: never run it because a change "needs" it. `check.sh` is
the normal finish line; switching is a separate request.

A reload or switch also lands in whatever another agent is working in, whichever
worktree it runs from (AGENTS.md, "Several agents, separate worktrees"). Run
`check-session.sh` only when the live session is what your change needs proving,
never to make an awkward result go away — and never to test code you did not
write.

## Ritual

```bash
./scripts/check.sh --strict          # 1. must pass first
nixos-rebuild --elevate=run0 switch --flake .#nixos
./scripts/post-switch.sh             # 2. host-only smoke test
```

`post-switch.sh` reports the login shell against `/etc/shells`, failed system
and user units, `mpd`/`mpd-mpris`/`playerctld`/the two scrobblers/the blissify
timer, the 0600 modes of the three credential files, the desktop units
(`waybar`, `side-peek`, `mako`, `wallpaper`, `polkit-gnome`, `hypridle`,
`now-playing`, `cliphist`, `cliphist-images`), `hyprctl configerrors`, a
warning when the loaded NVIDIA kernel module differs from the current system's
(reboot needed), a bounded `journalctl -b -p err` digest, and the package diff
against the previous generation. Items it cannot check (no Hyprland session, no
systemd user manager, a credential not created yet) are reported as skipped,
not failed. It must run on the host: without a system bus (inside `freebuff-box`)
it exits 2 instead of letting empty skips read as a pass. The NVIDIA warning and
journal digest are advisory: expected boot errors should not fail the switch.

A number in that diff is not automatically a problem — a nixpkgs bump moves
hundreds of paths. What matters is a *named* package you expected appearing as
`-` (removed) or a version moving backwards.

## What only a session shows

- **nushell**: a new terminal prints only `Startup Time: …`, no banner. The
  same holds for root when `run0` starts `nu`: the banner default is off
  system-wide (`programs.nushell.interactiveShellInit`), not only in this
  user's config. Root's very first shell still prints nushell's one-time
  "config file created" lines.   Older generations moved `~/.config/nushell/*.nu`
  aside as `*.bak` when the module took those files over; `home.backupFileExtension`
  is `"backup"` now, so a colliding real file is moved to `*.backup` instead of
  aborting activation. An OLD session keeps the old shell until it is restarted.
- **Desktop shell parts**: `systemctl --user status waybar side-peek mako
  wallpaper polkit-gnome hypridle now-playing cliphist cliphist-images` are
  `active (running)` and survive a restart; the top bar and side peek strip come
  back without a relogin. Pressing SUPER+L shows hyprlock and unlocks the
  session. The Waybar top bar (highlighted workspaces, now-playing label,
  clock, VPN, CPU/RAM click notifications, volume, larger DND bell, tray with
  context menus), the
  right-edge hover card showing the MPD cover/title/artist, the compact
  top-centre MPD song-change toast with cover, SUPER+S session
  menu, clipboard history (SUPER+SHIFT+V), speaker and microphone volume-key
  OSD, media-key remaining-time OSD (SUPER+I shows it), tray-click focus
  (Yapfast should switch to its workspace without turning urgent/red) and the
  polkit-gnome prompt are session-only: check them by eye or key after the
  switch. The old `hyprpolkitagent` from a pre-switch session is stopped by
  `polkit-gnome.service` before it starts.
- **Hyprland**: `hyprctl configerrors` is silent after
  `./scripts/check-session.sh` — a Lua edit is only applied by a reload.
- **Keybinds**: a script that is not executable, or a misspelled `hl.*` call,
  only shows up when pressed.

## Rolling back

```bash
nixos-rebuild --elevate=run0 switch --rollback     # previous generation, same boot
```

New implementations also appear in the systemd-boot menu, so a broken session
can be recovered from there. Say which generation you rolled back to; the
generation number is the only durable reference.
