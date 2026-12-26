# nixos-config

Single-host NixOS flake (`nixosConfigurations.nixos`) with home-manager managing
the `main` user. Everything about the machine is described here; the only state
outside the store is `/home`, the bootloader, `/etc/nix/access-tokens.conf` and
the `main` account's password. `users.users.main.hashedPassword` is deliberately
left unset and the password is set with `passwd` at runtime, so a rebuild cannot
reset it or commit a hash to the repo.

Agent-facing rules for working in this repo live in [AGENTS.md](AGENTS.md).

## How the pieces fit together

```
flake.nix                     inputs, nixosConfigurations.nixos, repo tooling
└── hosts/nixos/              everything tied to this machine
    ├── hardware.nix          disks, UUIDs, kernel modules
    ├── filesystems.nix       Btrfs options, zram, scrub
    ├── network.nix           hostname, interface, static address, DNS, no wait-online
    ├── peripherals.nix       C-Media DAC rules, gaming-mouse access and wheel quirk
    ├── platform.nix          the architecture (read by flake.nix too)
    ├── home-manager.nix      attaches home/nixos.nix to user `main`
    └── default.nix           imports the groups below
        ├── modules/<group>/  settings that would survive a move to new hardware
        └── home/nixos.nix    the `main` profile (imports home/programs/*)
```

- **`hosts/<host>/`** is the only place that names this hardware. Copying the
  directory and changing `platform.nix` is what targeting a second machine
  would take; modules below stay shared.
- **`modules/`** is split by concern. Each group's `default.nix` is an import
  list plus any group-wide setting — the options themselves are in the sibling
  files, so a group header is the quickest way to find where something lives.
- **`home/`** is the user profile. It is imported twice: by the system through
  `hosts/nixos/home-manager.nix`, and by `homeConfigurations."main@nixos"` for
  standalone builds. Both see the same package set, so they cannot diverge.

## Layout

```
flake.nix              inputs + outputs (nixosConfigurations, homeConfigurations)
hosts/nixos/           machine-specific: hardware, filesystems, networking, home-manager glue
modules/               shared NixOS modules, grouped by concern
  core/                boot, locale, networking, users, shell, packages
  hardware/            GPU drivers
  desktop/             audio, theming (stylix), Hyprland
  gaming/              steam, gamescope, tools, uinput rule
  services/            gc, keyrings
  agents/              agent tooling (freebuff, nix-index)
home/
  common.nix           home-manager settings shared by every profile
  nixos.nix            profile entry point (imports common, scripts and programs/)
  programs/            program group (default.nix imports the sibling modules)
    hyprland.lua       the actual Hyprland config (keybinds, rules)
  scripts/             *.sh linked to ~/.scripts by home-manager
.agents/               MCP server config, on-demand agent skills, local review notes
  skills/              nixos-option-lookup, nixos-verify, nixos-switch,
                       nixos-audit, nixos-music, nixos-worktree, ponytail
.codebuffignore        extra Codebuff/Freebuff index rules (worktrees out, notes in)
scripts/agent-worktree.sh  per-agent git worktrees: new, list, remove
scripts/check.sh       the repository's checks (see Commands)
scripts/check-session.sh  reload the live Hyprland session and report errors (host only)
scripts/check-lock-inputs.sh  which inputs pin their own nixpkgs, which follow
scripts/check-docs.sh  report README/skill drift (advisory)
scripts/check-sandbox.sh  assertions against the installed freebuff sandbox (host only)
scripts/measure.sh     union closure size of packages, for sizing a removal
scripts/nix-eval.sh    nix eval that can see untracked files
scripts/pty-run.sh     run an interactive program with a pty, for checking it
scripts/post-switch.sh read-only smoke test of the state a switch should produce (host only)
scripts/test-scripts.sh  pure-logic, stub-driven music flows and static-list tests (tag cleaners, PNG, shares, notify watcher, worktree helper; run by check.sh)
scripts/untracked.sh   intent-to-add helpers shared by check.sh and nix-eval.sh
.githooks/pre-commit   fast lint of staged files (opt in per clone)
.github/workflows/     CI: the fast half of check.sh on every push and PR
```

## What each module does

| File | Contents |
| --- | --- |
| `modules/core/default.nix` | flakes, unfree packages, firmware, `nix-ld`, `nix.optimise`, Nix GC headroom (`min-free`/`max-free`), journald 1 GiB cap, glibc malloc session tuning (8 arenas, fixed 128 KiB thresholds, THP via `hugetlb=1`), mold for user-session compiles (local Nix source builds opt in per derivation and use a 32 KiB tcache during the build), base packages (including `libarchive`/`bsdtar` and `_7zz-rar`), the `access-tokens.conf` include |
| `hosts/nixos/default.nix` | host assembly; nix-daemon runs at nice 10 so rebuilds yield to interactive work; CUDA built for the GPU's single compute capability (7.5), not nixpkgs' ten-architecture default |
| `hosts/nixos/peripherals.nix` | C-Media DAC soft-mixer/hardware level; gaming-mouse `uaccess` rule and libinput high-resolution wheel quirk |
| `hosts/nixos/hardware.nix` | disks and UUIDs, kernel modules, microcode, NVMe `none` I/O scheduler |
| `modules/core/boot.nix` | systemd-boot (2 s menu timeout), CachyOS kernel, BBR3 and zram sysctls, `zswap.enabled=0`, `nowatchdog`, THP `madvise`/`defer+madvise`, sched-ext CPU scheduler (`scx_flow`) |
| `modules/core/locale.nix` | timezone, `en_GB` locale, console keymap |
| `modules/core/networking.nix` | networkd/resolved policy and nftables as the firewall backend; addresses and wait-online live in the host |
| `modules/core/shell.nix` | nushell (incl. `/etc/shells`) with the welcome banner off system-wide, dash as `/bin/sh` |
| `modules/core/users.nix` | the `main` account and its groups (`wheel`, `gamemode`); `run0` elevation with cached polkit auth; sudo disabled and shimmed to run0; patched `pkexec` so a terminal prompt stays in the terminal |
| `modules/desktop/audio.nix` | pipewire/wireplumber and rtkit; 512-sample PipeWire quantum for lower game audio latency; RNNoise noise suppression on the default microphone (WirePlumber smart filter) |
| `modules/desktop/stylix.nix` | vendored base16 palette (`rose-pine.yaml`), Rose Pine icons, Catppuccin Mocha Mauve cursors, fonts (shared with the standalone home profile) |
| `modules/desktop/themes.nix` | NixOS-only theming: extra font packages, console font, default Xcursor fallback theme |
| `modules/desktop/hyprland.nix` | compositor, XWayland, xdg portals, GVfs (Luciole's Trash and remote mounts) |
| `modules/hardware/nvidia.nix` | NVIDIA driver, modesetting, `hardware.graphics` |
| `modules/gaming/default.nix` | Steam (with SLSsteam loaded via `LD_AUDIT`, built with desktop notifications disabled, and the Catppuccin cursor theme in its FHS; SLSsteam reads its config from `~/.config/SLSsteam/config.yaml`, which ASSella manages), ASSella (a fork of ACCELA, packaged locally from its pinned release AppImage: downloads Steam depots and registers the games in the Steam library through SLSsteam; `faugus-launcher` stays for non-Steam games), gamescope (defaulting to 1080p integer-scaled to 4K fullscreen, with the `enableWsi` Vulkan WSI layer), GameMode (`renice` 10 and the performance CPU governor while a game runs), launchers (no Wine: Proton only), osu!lazer (`osu-lazer-bin`, the release AppImage build, because the source build has no score submission or multiplayer), `PROTON_ENABLE_WAYLAND=1` in the session so Proton-CachyOS and Proton-GE use Wine's Wayland driver while XWayland stays for X11-only apps, the `ntsync` kernel module loaded at boot so Proton-CachyOS and Proton-GE use NTSync by default (disable per launch with `PROTON_NO_NTSYNC=1`) |
| `modules/gaming/autoclicker.nix` | uinput enable and `uaccess` for theclicker's synthetic clicks |
| `modules/services/gc.nix` | weekly `nix-collect-garbage --delete-older-than 30d` |
| `modules/services/keyrings.nix` | GNOME Keyring via PAM |
| `modules/agents/default.nix` | the sandboxed `freebuff` wrapper, `freebuff-raw`, `freebuff-box`, the host-side notification watcher (`freebuff-notify.sh`), nix-index-database, nix tooling |
| `home/common.nix` | `stateVersion`, shared packages (including `yapfast` with a local patch that shows notifications for messages in other conversations while its window is in front), standard XDG user directories (managed `user-dirs.dirs` replaces an existing file; other collisions move the existing file to `*.backup`) |
| `home/programs/default.nix` | program group header (imports the sibling modules); desktop apps, foot settings and its systemd server (started with the Hyprland session; keybinds use `footclient`), Luciole (default GUI file manager: archives, previews and drag-out to other apps) with yazi/lazygit kept for terminal use, `fd`/`ripgrep` for yazi search, the `yazi-directory` desktop entry (`footclient -e yazi %f`) as a fallback that opens a folder from `xdg-open` in Yazi inside a foot window, yazi's built-in archive preview via `_7zz-rar`, `ouch-rar` for archive work, mpv, MangoHud config (VRAM, RAM, GPU/CPU temperatures and power, GPU clocks, GameMode status), autoclicker entry, the `ip-toggle` desktop entry that runs `ip-toggle.sh` from the app launcher, MPRIS daemon (`playerctld`, restarted on failure; SUPER+media uses `player-shift.sh`, whose notification is replaced on each press and shows the playing track's art), `android-tools`, Xcursor helpers (`xrdb`, `xsetroot`), a `pkttyagent` wrapper that keeps terminal prompts from systemd tools (run0, the sudo shim, systemctl, ...) in the terminal |
| `home/programs/amethyst.nix` | Amethyst Mod Manager (`amethyst-mod-manager` from nixpkgs) plus the managed `amethystmodmanager-nxm.desktop` handler and `x-scheme-handler/nxm` default, so Nexus Mods "Mod Manager Download" links open Amethyst; settings live in `~/.config/AmethystModManager`, mods default to `~/Games/Amethyst` |
| `home/programs/atomic-chat.nix` | Atomic Chat (local LLM chat app; no nixpkgs package): the pinned x86_64 release AppImage extracted and wrapped with `appimageTools.wrapAppImage`, with the `atomic-chat-package-managed` marker beside `usr/bin/Atomic-Chat` so the built-in self-updater stays off and the flake owns updates, plus the `chat.atomic.app` desktop entry and hicolor icons; models and engines download inside the app on first use |
| `home/programs/nushell.nix` | shell config: banner off, startup time, fuzzy tab completion, last-command duration (ms, or h/m/s) in the right prompt; direnv/nix-direnv, zoxide and fzf with nushell integration; `unzip <archive> [dest]` wraps `7zz` with path completion and creates `dest`; `freebuff-music` to launch `freebuff` with the music directories shared |
| `home/programs/hyprland.nix` | loads `hyprland.lua` (XWayland cursor/Xresources setup, keybinds, rules and autostart; animations, shadows and blur are off and update/donation popups are disabled for a lighter session), filling in the stylix cursor path and size and importing `GDK_SCALE` and `PROTON_ENABLE_WAYLAND` into systemd for apps Noctalia launches as user services |
| `home/programs/noctalia.nix` | bar/launcher UI, lock screen and idle timer (systemd user unit); readline text shortcuts, apps launched as systemd user services, tinted notification icons shown above fullscreen windows, shell animations and popup/panel shadows off, clipboard image action opens swappy |
| `home/programs/coding.nix` | Zed plus its language servers and terminal tools; `zeditor --wait` as the default CLI editor |
| `home/programs/llm.nix` | `llama-cpp-cuda` and the `llm` launcher (`home/scripts/llm.sh`): GGUF presets from `~/Models`, CUDA offload sized by `--fit` |
| `home/programs/browsers.nix` | LibreWolf (default handler) and Chromium; `dev.noctalia.luciole.desktop` as the default handler for directories; the managed `mimeapps.list` replaces an app-rewritten file, so a switch cannot stop on a `*.backup` collision |
| `home/programs/steam.nix` | Proton-CachyOS and Proton-GE in `compatibilitytools.d`; the `~/.local/share/SLSsteam/SLSsteam.so` symlink to the same notification-patched store binary that ASSella looks for (it does not read Steam's `LD_AUDIT`, and treats a path under `/nix/store` as Nix-managed instead of offering Headcrab); the `steamnetsock-patch` library (built from a pinned source revision) installed at `~/.config/SLSsteam/tools/netsock/netsock.so` on each switch, where ASSella's Netsock launch option loads it (Headcrab installs the same file; this profile replaces Headcrab); no declarative ACCELA config (ASSella manages its own settings); an activation step that makes the old read-only ACCELA `steam_headers.db` writable (legacy root path and `~/.local/share/ACCELA/db/steam_headers.db`) so ASSella cache writes do not fail with a readonly database error |
| `home/programs/music.nix` | MPD + rmpc local library, `mpd-mpris` for media keys, `listenbrainz-mpd` and `mpdscribble` scrobbling (token and Last.fm password read from files under `~/.config`, outside the store), `yt-dlp` through the `music-fetch` wrapper, a beets config that matches downloads to MusicBrainz by fingerprint (the AcoustID key is read from `~/.config/beets/acoustid-key`, outside the store) and fetches cover art into `~/Music`, `music-retag` to clean and fingerprint-match what an earlier import left untagged (it keeps item IDs and backs up the beets database before writing), and locally packaged `blissify` with a daily analysis timer for the rmpc `S` similar-song queue (a wrapper exports the `MPD_HOST`/`MPD_PORT` defaults so the timer, keybind and shell calls do not warn, and `music-fetch` skips the update when the analysis database is not present), and a local patch that makes `listenbrainz-mpd` count a restart after pause as a new listen, matching `mpdscribble`, and a beets package override that fixes `discogs-client`'s pname so the discogs plugin builds on this nixpkgs pin (upstream nixpkgs#607330; drop it when nixos-unstable includes that fix) |

The packages this repository builds from source on this machine
(`llama-cpp-cuda`, `blissify`, the patched `listenbrainz-mpd`, `quadra`,
`nightcap-android`, `sls-steam`, `steamnetsock-patch` and `yapfast`) opt in to mold and set
`GLIBC_TUNABLES=glibc.malloc.tcache_max=32768` in their build environment. This
build-only tcache setting keeps medium allocations in per-thread caches during
compilation without making long-lived desktop processes retain the extra
memory. This avoids a global stdenv/linker override, which would change every
derivation hash and lose cache.nixos.org substitutes. Nix itself already links
mimalloc; it is not preloaded into build derivations because that crashes CUDA's
`cicc`. SLSsteam's Makefile hardcodes `g++` and its linker flags, so `sls-steam`
only gets the build-time tcache setting; it also carries a local patch that makes
its logger skip desktop notifications, so SLSsteam and its Lua plugins stay quiet
without touching the config.yaml ASSella manages. The patched `faugus-launcher` is also
rebuilt from source, but the change is a few lines of Python, so it needs no
linker or allocator opt-in.

## Inputs

All inputs are pinned in `flake.lock`. Only two keep their own `nixpkgs`, and
only where the pin pays for itself. `chaotic`'s cache is built against chaotic's
own nixpkgs, so following the root one would turn the CachyOS kernel and Proton
into local compiles; `yapfast` has no cache and builds a large Rust tree, so its
pin keeps a nixpkgs-only bump from rebuilding it. Each pin is its own source
tree in the store and follows whatever its upstream flake locks, so a root
bump leaves both where they are.

Everything else follows the root `nixpkgs`: `home-manager`, `stylix`,
`llm-agents`, `nix-index-database`, and also `quadra` (which compiles
locally either way), `nightcap` (which ships the release AppImage, so nothing
compiles), `nightcap-android` (a small source build that is cheap to
rebuild, and whose own pin added no paths the system did not already have),
`sls-steam` (a small local build that hooks Steam, loaded via `LD_AUDIT`).
ASSella is not an input: it has no upstream flake or nixpkgs package, so
`modules/gaming/default.nix` fetches and wraps its pinned release AppImage
directly; update it by changing the version and hash there. Atomic Chat is
wrapped the same way in `home/programs/atomic-chat.nix`.
`chaotic` provides the CachyOS kernel and Proton builds; `quadra`,
both `nightcap` editions (`nightcap` is the Mac client, `nightcap-android` the
Android one, installed as `mocktail` so the two coexist), `sls-steam`,
ASSella, `yapfast`, `llm-agents` and `nix-index-database` are packages and
modules that are absent from or older in nixpkgs. Removing an input means
removing its consumer as well.

Because of that split, update selectively: `nix flake update nixpkgs` bumps the
root package set and everything that follows it, which now includes `quadra`,
`nightcap`, `nightcap-android` and `sls-steam`. `chaotic` and `yapfast` only
move when named, and ASSella and Atomic Chat move only when their pinned
AppImage URLs in `modules/gaming/default.nix` and `home/programs/atomic-chat.nix`
change. A bare `nix flake update` updates everything at once, which defeats the
pins.

## GitHub token

No secret is tracked here. `nix` needs a GitHub token to avoid the anonymous
rate limit, and it reads one from a file the repository only points at:

```sh
# /etc/nix/access-tokens.conf, root-owned and mode 0400
access-tokens = github.com=<token>
```

`modules/core/default.nix` adds `!include /etc/nix/access-tokens.conf` to
`nix.extraOptions`, so the value never enters the store and can be rotated by
editing that file and restarting `nix-daemon` — no rebuild. Create the file on
a fresh machine before the first switch: the daemon reads the include at start
and refuses to run if it is missing or malformed.

## User scripts and the Hyprland config

- `home/scripts/default.nix` links every `*.sh` file in that directory to
  `~/.scripts/<name>`; other files and subdirectories are ignored. Add a script
  there, `git add` it (a flake only sees tracked files, so an untracked script
  silently disappears from the profile even though `check.sh` intent-adds it
  for its own run) and `chmod +x` it (the store keeps the source mode;
  `scripts/check.sh` fails without it), then reference it by absolute path.
  `screenshot-common.sh` is sourced by the three screenshot scripts and
  `gsr-common.sh` by the two replay-buffer scripts, rather than run directly.
  The replay buffer is 30 s of 1080p60 HEVC (`-r 30`, saved whole by
  `gsr-clip.sh`), and it records every application's audio except MPD's
  "Music Player Daemon" stream, mixed with the default microphone; the
  saved-clip notification has a "Play in mpv" action. The capture settings and
  their reasons live in `gsr-common.sh`.
  `screenshot-common.sh` replaces the clipboard with empty text once a capture
  starts, so a paste before the new image is copied cannot send the previous
  screenshot. `wl-copy --clear` is not used: it sets a null selection, which
  Noctalia's clipboard service treats as a closed source and restores the
  previous clipboard (the old screenshot) from its backup; a live empty-text
  selection is never restored. Each script validates the PNG before copying;
  the window script runs `grimblast save` and copies the file with `wl-copy`
  itself, so a failed capture leaves no image on the clipboard instead of
  copying an empty one.
  `screenshot-region.sh` execs wayfreeze and hands the capture to
  `screenshot-region-body.sh`, which the after-freeze shell sources: a
  single-quoted `--after-freeze-cmd` is opaque to `sh -n` and shellcheck, a
  separate file is not. The region body grabs the selected region as raw PPM
  while wayfreeze holds the frame, dismisses the overlay, then runs `pnmtopng`
  (from `netpbm`) to encode the PNG and copy it, so the screen is not frozen
  for the compression. `ip-toggle.sh` switches `enp34s0` between its two
  static addresses (`192.168.0.136/22` and `192.168.0.201/22`) in the running
  system: it writes a world-readable drop-in under `/run/systemd/network`
  (networkd runs as the unprivileged `systemd-network` user, so an unreadable
  drop-in makes it unmanage the link and drop the address) and reloads it
  with `networkctl`, re-running itself with `run0` for root. It adds the new
  address while the old one stays, removes the old one only after the new one
  is up, and restores the old address if the switch fails, so a failure does
  not leave the link with no IPv4 address. The `ip-toggle`
  desktop entry in `home/programs/default.nix` runs it from the app launcher.
  The choice lasts until reboot, after which `hosts/nixos/network.nix` applies
  again.
  `music-common.sh` holds the tag cleaners for
  `music-retag.sh` (and the tests). `scripts/check.sh` also fails
  when a `$HOME/.scripts/*.sh` path named in `hyprland.lua` has no matching
  file, since a renamed script would leave a keybind that silently does
  nothing. It also fails when the monitor in `hyprland.lua` and `gsr_monitor` in
  `gsr-common.sh` disagree, since the recorder would otherwise only report that
  when F9 is pressed. The directory currently holds `blissify-sync.sh`,
  `gsr-clip.sh`, `gsr-common.sh`, `gsr-toggle.sh`, `ip-toggle.sh`, `llm.sh`,
  `music-common.sh`, `music-fetch.sh`, `music-retag.sh`, `player-shift.sh`,
  `screenshot-common.sh`, `screenshot-full.sh`, `screenshot-region-body.sh`,
  `screenshot-region.sh`, `screenshot-window.sh` and
  `theclicker-toggle.sh`.
- `home/programs/hyprland.lua` is read as an opaque string, so Nix cannot
  typecheck it; the `lua` check in `flake.nix` runs `Hyprland --verify-config`
  on every `.lua` under `home/programs/`, which catches a misspelled `hl.*` call, an
  unknown config key and a bad argument as well as a syntax error. Only a
  running session can apply an edit, so `scripts/check-session.sh` reloads it
  and prints `hyprctl configerrors`; it refuses to run without
  `HYPRLAND_INSTANCE_SIGNATURE`, and is kept out of `check.sh` so a check never
  reloads the compositor the user is working in.

## Sandboxed agent

`freebuff` runs as `main` with no boundary of its own: it can read every file
that user can and, as a member of `wheel`, elevate through run0's polkit
prompt. `freebuff-box` (`modules/agents/freebuff-box.sh`) wraps it in bubblewrap,
and the system installs that wrapper as `freebuff`, so a bare name from any
shell, script or desktop entry is sandboxed — not just nushell. The unsandboxed
binary is `freebuff-raw`; `freebuff-box` remains callable directly.

Inside the sandbox `/home` is an empty tmpfs, `/mnt`, `/media`, `/tmp`,
`/var/tmp`, `/srv` and `/root` are empty, and `/` is read-only. `/run` is a
fresh tmpfs, so no session bus, keyring or wayland socket is reachable (that
also covers `/run/user` and `/run/media`); only `/run/current-system`,
`/run/booted-system`, `/run/opengl-driver`, `/run/wrappers` and
`/run/systemd/resolve` are bound back read-only, which is what keeps DNS and
the store-linked tools working. The host nscd socket is not bound: glibc's
files lookup would ask it and get the host `/etc/hosts` instead of the
sandbox's per-run entry. `/nix` stays readable so
`nix develop` and direnv work, and the nix daemon socket is left reachable for
the same reason: masking it would break every `nix` command inside. The
clipboard, `pkexec` and anything else that needs the session bus are therefore
unavailable by design. Git works, but over ssh it cannot authenticate: `~/.ssh`
is masked and no agent socket survives, so commit inside the box and push from
the host. (The generated `/etc/ssh/ssh_config` carries no `Include` any more —
`programs.ssh.systemd-ssh-proxy` is off — because a root-owned include appears
as `nobody` inside a user namespace and makes ssh refuse to start.)

Namespaces only make the kernel *refuse* things; `modules/agents/seccomp-filter.c`
adds a seccomp filter so the kernel never runs them. It is compiled at build time
with libseccomp and handed to `bwrap --seccomp`, which installs it in the
sandboxed process after its own mounts are done, so the box still builds while the
agent sees `Seccomp: 2`. It denies `ptrace`, `process_vm_*`, `bpf`,
`perf_event_open`, `io_uring_*`, `userfaultfd`, `keyctl`/`add_key`/`request_key`,
`open_by_handle_at`/`name_to_handle_at`, `mount`/`umount2`/`pivot_root`/
`chroot`/`setns`, the new mount API (`fsopen`, `fsconfig`, `fsmount`, `fspick`,
`open_tree`, `move_mount`, `mount_setattr`), module loading, `reboot`,
`kexec_load`/`kexec_file_load`,
`swapon`/`swapoff`, `acct`, `syslog` and the clock/hostname setters — all
returning `EPERM`. One rule filters an argument rather than a syscall:
`ioctl` requests equal to `TIOCSTI` return `EPERM`, closing the terminal
injection escape (CVE-2017-5226) that `bwrap --new-session` normally blocks.
The wrapper deliberately omits `--new-session` because it calls `setsid()` and
drops the controlling terminal, so the terminal's resize signal (`SIGWINCH`)
never reaches freebuff and a full-screen UI keeps its launch size after the
window is resized.

This is a deny-list, not an allow-list: an allow-list would break real toolchains
(JVM, Go, Rust and Node all use `clone`/`ioctl`/`mmap` combinations no curated
list keeps up with), so anything not listed above still runs. Three practical
consequences: a nested sandbox cannot be built inside (`mount` and `setns` are
gone, so `bwrap`/`flatpak`/`steam-run` fail there), a build step that
`chroot`s fails, and 32-bit programs cannot run at all — libseccomp wraps the
rules in an architecture check, so an i386 (`int 0x80`) or x32 syscall is killed
before the deny-list is consulted. `nix develop`, `nix eval`, python and git were
all verified working under the filter.

Three host paths are writable from inside by default. The directory the wrapper
starts in; a persistent sandbox home at
`~/.local/share/freebuff-sandbox-home` bound over `$HOME`, whose only seeded
content is the git author (`user.name` and `user.email` read outside the
sandbox — never SSH keys, GPG keys, credential helpers or `.git-credentials`);
and `~/.config/manicode`, bound through **read-write** so a sandboxed run keeps
its login, settings, directory trust and chat history, and the host sees what
the sandbox changed. Delete the sandbox home to reset it.

The wrapper refuses a project directory that is `/`, `$HOME`, one of the masked
paths (`/run`, `/tmp`, `/var/tmp`, `/mnt`, `/media`, `/root`, `/srv`), or an
ancestor of any of those. The project bind is applied after the tmpfs entries,
so starting in one of them would put a tree the sandbox hides back within reach.

A session that needs files outside the project can opt in for one launch:
`FREEBUFF_BOX_SHARE` holds whitespace-separated absolute paths — newlines
included; a path containing a space cannot be expressed — each bound read-write
in addition to the project. Nothing is shared unless it is named, a missing path
or a non-directory is an error, and a share is refused when it is `/`, equals or
contains `$HOME`, the sandbox home or `~/.config/manicode`, or equals or contains
a masked root (`/run`, `/tmp`, `/var/tmp`, `/mnt`, `/media`, `/root`, `/srv`).
Those binds would shadow the ones that hide them and put the host tree back
within reach. Retagging the music library is the current example
(`$HOME/Music`, `$HOME/.local/share/beets` for the database and
`$HOME/.config/beets` for the config); the `music-fetch`/`music-retag` wrappers
exec a store copy of the scripts directory (so `music-common.sh` sits beside
`music-retag.sh`), and `~/.scripts` does not need sharing.
`$HOME/.config/bliss-rs` is not shared by that recipe, so `music-fetch` skips
its `blissify update` inside the sandbox and the host timer analyzes new files.
Unset the variable and launch again to take the access away. In nushell,
`freebuff-music` (`home/programs/nushell.nix`) sets that same list for one
launch.

The manicode bind is a deliberate trade: the agent holds the account token either
way, so the bound directory is the same state it would need to work, but it is
also the same state it can damage. A prompt-injected run could rewrite
`settings.json`, pre-trust directories in `trusted-agent-dirs.json`, or trash
`credentials.json`; recovery is `freebuff login`, and the history is the only
thing that would actually be lost.

A later bind wins at the same path, so narrowing this is one line each: add a
`--ro-bind` for a file after the directory bind and that file stays readable but
immune (`device-key.json`, `trusted-agent-dirs.json`). Whether freebuff degrades
gracefully when it tries to write such a file is untested, which is why the
whole directory is writable here.

Each sandbox gets its own hostname (`freebuff-<pid>`), which Freebuff writes
on every chat log line. The wrapper also maps it to loopback in the sandbox's
`/etc/hosts`, because Freebuff's startup fingerprint runs `hostname -f` and
would otherwise wait on a DNS timeout for about 4 s. NixOS makes `/etc/hosts`
a symlink into the store and bubblewrap refuses to mount on a symlink
destination, so the wrapper resolves it with `readlink -f` and binds the
per-run file over that target. A host-side watcher
(`modules/agents/freebuff-notify.sh`) follows the project's chat logs in the
shared `~/.config/manicode/projects/` state and sends a desktop notification
when a new line from this sandbox says `Main prompt finished`, so a finished
turn does not leave the user waiting while the session hour runs. It runs
outside bwrap because the sandbox has no session bus; it reads only the logs,
starts from each log's size at launch so older turns (including a resumed
chat's history) never notify, and exits when the sandbox does.

Two further caveats: the project directory is genuinely writable, so a hook,
Makefile or script the agent leaves there runs unsandboxed the next time you
invoke it from the host; and `--share-net` keeps the network, which the agent
needs.

## Commands

```sh
# Evaluate + build the system without switching
nixos-rebuild dry-build --flake .#nixos

# Same, with nom for readable output
nixos-rebuild dry-build --flake .#nixos --log-format internal-json -v |& nom --json

# Apply. nixos-rebuild never elevates by itself, and sudo is a shim to run0
nixos-rebuild --elevate=run0 switch --flake .#nixos

# Fetch from YouTube Music (or any yt-dlp-supported site), import into beets,
# add MusicBrainz IDs, and refresh the blissify analysis
music-fetch 'https://music.youtube.com/watch?v=...'
music-fetch 'artist name song title'   # first YouTube search result
music-fetch --no-import 'https://example.com/audio'

# Clean the video-page junk out of the tags, then re-match the library by
# fingerprint, so artist and title are the ones scrobbling recognises. Only
# 0.95+ AcoustID matches are applied; item IDs are kept and the beets database
# is backed up to library.db.pre-music-retag.bak first.
music-retag                 # items with no MusicBrainz ID
music-retag -n              # list those items and change nothing
music-retag -n 'artist:...' # list what a query would match
music-retag 'artist:...'    # or retag a beets query
music-retag 'path::.*'      # every item, including ones that already have an ID

# The AcoustID application key chroma fingerprints with. beets' config is a
# store symlink, so the credential lives in this file instead, mode 0600.
printf '%s\n' '<application key>' > ~/.config/beets/acoustid-key

# One-time credentials, mode 0600. systemd skips each scrobbler until its file
# exists and is non-empty.
install -m600 /dev/null ~/.config/listenbrainz-mpd/token
install -m600 /dev/null ~/.config/mpdscribble/lastfm-password

# Run a local model. Weights are plain GGUF files in $LLM_MODELS (~/Models),
# not store paths: the launcher looks them up by preset and reports the Hugging
# Face repository when one is missing. --fit trades GPU layers and context for
# the 6 GB card instead of failing to allocate.
llm sec                     # Foundation-Sec-8B-Reasoning, interactive chat
llm qwen                    # Qwen3.5-9B, interactive chat
llm serve qwen              # llama-server, OpenAI-compatible on 127.0.0.1:8080

# Atomic Chat: local LLM chat app wrapped from the pinned release AppImage.
# Download models and engines inside the app on first launch.
atomic-chat

# Amethyst Mod Manager. First start creates ~/.config/AmethystModManager;
# connect Nexus in Settings > Connections > Nexus (Login via SSO), add the game,
# then deploy a profile. Nexus "Mod Manager Download" opens the nxm:// handler.
amethyst-mod-manager
amethyst-mod-manager-cli list-games
amethyst-mod-manager-cli list-profiles <game>
amethyst-mod-manager-cli deploy <game> <profile>
amethyst-mod-manager-cli launch <game> --profile <profile>

# Steam games: install them with ASSella (the maintained fork of ACCELA),
# which adds them to the Steam library through SLSsteam (restart Steam after
# an install). It needs a Hubcap API key (hubcapmanifest.com, Settings >
# Integrations > Hubcap API Key) to search and download, or manifest ZIPs for
# drag and drop. Use faugus-launcher only for non-Steam games.
assella

# Format, or fail if a file is not formatted (Nix and shell)
nix fmt
nix develop --command shfmt -w .
./scripts/check.sh --fast     # stop before the dry-build
./scripts/check.sh --strict   # ...and fail on evaluation warnings
./scripts/check.sh --no-home  # local run without the standalone profile
./scripts/check.sh --only monitor  # one stage: scripts, keybinds, monitor,
                              # format, eval, warnings, checks, dry-build

# Everything at once: script parsing and tests, keybind script paths, monitor
# consistency, formatting, evaluation, the fast flake checks (lint,
# shellcheck, shellformat, lua, home) and the dry-build (--fast stops before
# the dry-build). Marks untracked
# .nix/.sh/.lua/.yaml/.c files intent-to-add first, since Nix ignores them
# otherwise, and removes the marks it created on exit (content another agent
# staged for the same path is left alone). Holds an exclusive lock in the
# worktree's git directory while it runs and warns if the tree changed
# underneath it. Prints a summary of
# evaluation warnings (--strict makes them fatal). The dry-build uses nom only
# when stderr is a terminal, so captured output is plain.
./scripts/check.sh
nix run .#check             # from inside the repository

# Per-agent worktree: create .worktrees/<name> on branch agent/<name> from
# main, list them with clean/modified state, remove one once clean and merged
./scripts/agent-worktree.sh new fix-audio
./scripts/agent-worktree.sh list
./scripts/agent-worktree.sh remove fix-audio

# Apply the config to the running Hyprland session and report any complaints
# (host only; exits 2 when there is no session)
./scripts/check-session.sh

# Read-only check of what a switch should have produced: login shell vs
# /etc/shells, failed system and user units, the media units, credential file
# modes, noctalia.service, hyprctl configerrors, an NVIDIA kernel-module
# version warning, a bounded journal digest, and the package diff against the
# previous generation (host only; exits 2 when there is no system bus)
./scripts/post-switch.sh

# Pure logic, stub-driven music script flows and the sandbox wrapper's static
# lists: tag cleaners, fetch/retag/blissify-sync behaviour, PNG completeness,
# share parsing, the notification watcher, unsetenv/seccomp (also run by check.sh)
./scripts/test-scripts.sh

# README/skill drift (advisory) and installed-sandbox assertions (host only)
./scripts/check-docs.sh
./scripts/check-sandbox.sh

# Evaluate a value even when the module holding it is still untracked
./scripts/nix-eval.sh --json .#nixosConfigurations.nixos.config.boot.loader.timeout

# Run an interactive program with a pty; --plain strips escape codes for logs
./scripts/pty-run.sh --plain nu

# Which inputs keep their own nixpkgs (advisory, never fails)
./scripts/check-lock-inputs.sh

# Union closure size of one package, or several, before removing them
./scripts/measure.sh '.#nixosConfigurations.nixos.pkgs.prismlauncher'

# Tools used by the checks (actionlint, alejandra, shfmt, shellcheck, deadnix,
# statix, nom, nvd, jq, nix-index, desktop-file-utils)
nix develop

# The light shell CI uses (alejandra, bash, git only)
nix develop .#ci
```

Host-only checks exit 2 when this machine cannot run them: `post-switch.sh`
without a system bus (inside the agent sandbox) and `check-session.sh` without a
compositor. An exit 2 is a skip, never a pass. Everything else above runs inside
the sandbox; `test-scripts.sh` covers the sandbox's parsing and static lists
there, and `check-sandbox.sh` proves the installed boundary on the host.

`nix flake check` also builds the system derivation (`checks.<system>.toplevel`)
and the standalone home profile (`checks.<system>.home`).

`homeConfigurations."main@nixos"` evaluates the same profile standalone; the
system normally applies it through `home-manager.users.main`.

## Editing notes

- Format with `alejandra .` for Nix and `nix develop --command shfmt -w .` for
  the scripts (the `formatting` and `shellformat` checks fail otherwise).
- Where a setting goes: if it is tied to this machine's hardware or network, it
  belongs in `hosts/nixos/`; if it is system-wide, in the right `modules/`
  group; if it configures the user's session, in `home/`.
- `hosts/nixos/hardware.nix` is hand-maintained. It started life as the
  `nixos-generate-config` output, but the generator is no longer used: edit the
  file directly when disks or kernel modules change. Running
  `nixos-generate-config --show-hardware-config` still prints a fresh version to
  compare against.
- `.agents/mcp.json` pins `mcp-nixos` to a revision, so the MCP tools only
  change on purpose. `nix flake metadata github:utensils/mcp-nixos` prints the
  current rev to paste into that URL.
- `./scripts/check.sh` is the slow, complete gate; `.githooks/pre-commit` is the
  fast one (alejandra, statix and deadnix on staged files, plus the
  executable-bit check, shfmt and shellcheck on staged scripts). It is opt-in
  per clone:
  `git config core.hooksPath .githooks`, undone with
  `git config --unset core.hooksPath`.
- Evaluation warnings are summarized by `check.sh` and fatal under `--strict`;
  they have already caught real breakage here (a dropped `99-*.network` unit),
  so treat one as a defect rather than noise.
- Numbered reviews and plans belong in the main checkout's `.agents/reviews/`
  (gitignored and not present in a new worktree, so notes quoting paths or
  command output stay local); that way an item list survives a context reset
  and can be answered point by point.
- More than one agent can work in this repo at once: make changes in your own
  git worktree under `.worktrees/` on branch `agent/<name>` (script above;
  start `freebuff` in the main checkout, then `cd` into the worktree). The
  worktree starts at `main` HEAD and does not contain the main checkout's
  uncommitted changes; review notes stay in the main checkout's
  `.agents/reviews/`. `check.sh` and `nix-eval.sh` take an exclusive lock in
  their worktree's git directory while their intent-to-add marks are in the
  index, so separate worktrees run in parallel, and `check.sh` warns when the
  tree changed while it ran. In the main checkout itself, stage explicit paths
  rather than `git commit -a`, and treat a failure in a file you did not edit
  as someone else's work to report, not to revert. See "Several agents,
  separate worktrees" in [AGENTS.md](AGENTS.md).
- `.codebuffignore` is applied after `.gitignore` for Codebuff/Freebuff's file
  tree and tree-sitter index. It keeps per-agent worktrees and local build
  outputs out of the index, and re-includes the markdown review notes in
  `.agents/reviews/` so agents can read them with file tools.
- Agent procedures live in `.agents/skills/<name>/SKILL.md` and load on demand,
  so `AGENTS.md` stays a short list of rules: `nixos-option-lookup` for option
  and package lookups, `nixos-verify` for the check loop and tool paths,
  `nixos-switch` for applying and verifying the config, `nixos-audit` for
  reviewing notes and writing a verified audit, `nixos-music` for the
  MPD/beets/scrobbling stack, `nixos-worktree` for creating and cleaning up a
  per-agent git worktree. `ponytail` is installed verbatim from
  `dietrichgebert/ponytail` and is configured to run at `lite`, which is
  "build what was asked, name the smaller option in one line".
- `.github/workflows/checks.yml` runs `nix develop .#ci --command
  ./scripts/check.sh --ci --strict`, so a push still gets the script, format,
  eval, lint and workflow checks on a machine that cannot build this system.
  The runner is weak, so the expensive work is local only: the dry-build, the
  `lua` check (a 1.2 GiB Hyprland closure) and the `home` check (builds every
  package in the standalone profile, yapfast's Rust tree included). `--ci`
  leaves those two out but `nix flake check --no-build` still evaluates them,
  and `.#ci` omits `nix-index`, which is not in cache.nixos.org and so would
  compile on every cold runner.
- Check options against this flake, never `nixos-option`:
  `nix eval .#nixosConfigurations.nixos.options.<path>.description`
