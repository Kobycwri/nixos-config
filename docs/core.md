# Core system notes

Background moved out of `modules/core/*.nix` and `modules/services/*.nix`.

## Core defaults (`modules/core/default.nix`)

- Nix: `experimental-features = ["nix-command" "flakes"]`;
  `min-free = 5 GiB`, `max-free = 20 GiB` (collect old paths automatically when
  disk space gets tight).
- The GitHub token stays out of the repo and the store:
  `nix.extraOptions` has `!include /etc/nix/access-tokens.conf`, a root-only
  (0400) file maintained by hand and rotatable without a rebuild. The daemon
  reads it at start, so it must exist before the first switch that adds this
  line, or `nix` itself fails to start.
- `nix.optimise.automatic = true` deduplicates the store on a timer (replaces
  the deprecated `auto-optimise-store`). Old generations are deleted by
  `modules/services/gc.nix`.
- `programs.ssh.systemd-ssh-proxy.enable = false`: NixOS's ssh config includes
  systemd's proxy snippet from the store. Inside a user-namespace sandbox
  (bubblewrap, containers, the agent box) root is not mapped, so that root-owned
  include appears as `nobody` and ssh refuses to run with "Bad owner or
  permissions". Nothing here uses the proxy (it serves vsock/ssh:// connections
  to systemd machines), so dropping it keeps ssh working in every sandbox.
- `nixpkgs.config.allowUnfree = true`,
  `hardware.enableRedistributableFirmware = true`.
- `services.journald.settings.Journal.SystemMaxUse = "1G"`: caps the journal at
  1 GiB instead of systemd's default of 10% of the filesystem (up to 4 GiB).
- `environment.sessionVariables.GLIBC_TUNABLES`:
  `glibc.malloc.arena_max=8`, `trim_threshold=131072`, `mmap_threshold=131072`,
  `hugetlb=1`. Cap per-thread arenas at 8: the glibc default on 64-bit is 8 per
  core (48 on this 6-core host); 8 gives one arena per core plus two slots of
  headroom without the 48-arena memory reserve. Keep trim and mmap thresholds
  static at 128 KiB (glibc otherwise grows them dynamically up to 64 MiB trim
  and 32 MiB mmap). `hugetlb=1` marks large malloc allocations with
  `MADV_HUGEPAGE`; THP itself stays madvise-only in `boot.nix`. `hugetlb=2`
  (preallocated `MAP_HUGETLB`) is not used.
- `NIX_CFLAGS_LINK_${pkgs.stdenv.cc.suffixSalt} = "-fuse-ld=mold"` makes Nix's
  compiler wrappers use mold for interactive builds. The Nix daemon does not
  inherit session variables, so cached Nix builds keep their cache hits and the
  packages this repo compiles locally opt in in their own derivations. Those
  builds also set `tcache_max=32 KiB` in their build env (not here), so
  compilation gets larger per-thread caches without long-lived desktop
  processes retaining that memory.
- `programs.nix-ld.enable = true` runs prebuilt (FHS) binaries that nixpkgs does
  not wrap, e.g. downloaded release tarballs. Nix-packaged tools such as Zed's
  language servers are reached through their own PATH instead
  (`modules/apps/coding.nix`).
- System packages: `wget`, `git`, `btop-cuda`, `libarchive`, `_7zz-rar`
  (encrypted archives and RAR codecs), `mold`, `compsize`, `dash`. Root's
  interactive tools stay system-wide; user-facing ones (`fastfetch`, `nvtop`,
  `dust`) live in `modules/apps/cli.nix`. `7zz` backs Yazi's archive
  preview/extract.
- `modules/core/default.nix` also imports `home.nix`, the base user profile
  (see `docs/user.md`).

## Boot (`boot.nix`)

- systemd-boot, `configurationLimit = 10`, editor off (systemd-boot has no
  password; leaving the editor on lets anyone at the keyboard boot with
  `init=/bin/sh` and read root's files), EFI variables writable, 2 s menu
  timeout.
- `kernelPackages = pkgs.linuxPackages_cachyos` from the `chaotic` input
  (nixpkgs has no `linuxPackages_cachyos`); BBR3 congestion control is one of
  its features.
- `kernelParams = ["zswap.enabled=0" "nowatchdog"]`: zram is the only swap
  device and already compresses pages, so zswap would compress them once before
  zram compresses them again. `nowatchdog` turns off the NMI watchdog (it holds
  a hardware performance counter) and the timer lockup detector; a hung system
  then gives no lockup warning or stack trace. Remove it to debug a lockup.
- sysctl: `kernel.sysrq = 0`, `net.core.default_qdisc = "fq"`,
  `net.ipv4.tcp_congestion_control = "bbr3"`, `net.ipv4.tcp_mtu_probing = 1`,
  `vm.page-cluster = 0` (no swap readahead for zram), `vm.swappiness = 100`
  (prefer compressed anonymous pages to dropping page cache).
- Transparent Huge Pages in `madvise` mode with `defer+madvise` defrag:
  `always` inflates resident memory and compaction work. `hugetlb=1` in the
  session then marks malloc heap memory with `MADV_HUGEPAGE`, so only opt-in
  memory gets huge pages.
- `services.scx-loader` with `scx_flow`: a sched-ext scheduler that ranks tasks
  by a latency score, so short tasks that wake often (games, audio, compositor)
  run ahead of long CPU work such as builds. The kernel falls back to its
  default scheduler if `scx_flow` stops.

## Locale (`locale.nix`)

`Europe/London`, `en_GB.UTF-8`, console keymap `uk` (TTY only; Hyprland sets
the layout in `modules/desktop/hyprland.lua`).

## Networking policy (`networking.nix`)

Addresses, interface names and DNS servers are host-specific and live in
`hosts/nixos/network.nix`.

- `useDHCP = false`: addresses are declared per link. Leaving `useDHCP` at its
  default generates `99-*-dhcp.network` units that also match `enp34s0` and
  only lose to `10-enp34s0.network` by file-name order.
- `useNetworkd = true`: networkd is the manager, not the scripted dhcpcd path.
- `tempAddresses = "enabled"` (the host always uses IPv6 privacy addresses).
- `nftables.enable = true`: nftables is the built-in stateful firewall backend.
  Nothing uses Docker or libvirt, so nothing depends on iptables.
- `services.resolved.enable = true`.

## Shell (`shell.nix`)

- nushell for the host user (`primaryUser`), `dash` as `/bin/sh`
  (`environment.binsh`): user scripts in the feature `scripts/` directories run
  under `sh`, so `/bin/sh` has to stay POSIX.
- `environment.shells = [pkgs.nushell]`: `/etc/shells` is built from it; without
  it polkit and `chsh` report the login shell as invalid (and polkit is what
  run0 asks).
- `programs.nushell.interactiveShellInit` turns the welcome banner off
  system-wide. Root has no nushell config of its own, and run0 starts `$SHELL`
  (nushell) as root, so a config-less `nu` would print the banner on every
  elevation. It is installed as a vendor autoload in the system profile, which
  every user's nu reads after `config.nu`; the user autoload can still turn it
  back on.

The user's nushell config is in the `home-manager.users.${config.primaryUser}`
block of the same file:

- banner off, startup time; fuzzy tab completion; right prompt with last exit
  code, command duration (ms, or h/m/s) and clock. `CMD_DURATION_MS` is the
  sentinel "0823" until the first command.
- `unzip <archive> [dest]` wraps `7zz` with path completion, `~` expansion and
  folder creation.
- `freebuff-music` launches the sandboxed `freebuff` with the music directories
  shared (`~/Music`, `~/.local/share/beets`, `~/.config/beets`).
- `direnv`/nix-direnv, `zoxide` and `fzf` with nushell integration.
- `programs.nushell.package = null`: nushell comes from the system; this only
  writes its config. `loadSessionVariables = true` makes `env.nu` pick up
  `home.sessionVariables` and the system environment, so a login shell outside
  Hyprland works (the 26.11 default, set now to avoid a warning).

## Users and elevation (`users.nix`)

- `options.primaryUser` (a string) is set by `hosts/nixos/user.nix` (here
  `main`); the module creates that account with groups `wheel` and `gamemode`.
  The gamemode group lets GameMode helpers (CPU governor, split-lock toggle)
  run through polkit without a password prompt; a new login is needed for the
  group to reach the running session. Login shell: nushell.
- Passwords are managed with `passwd` at runtime, not `hashedPassword` in the
  repo; `users.mutableUsers` stays at its default `true`, so a rebuild does not
  reset them.
- `security.run0`: systemd's elevation tool — no setuid binary, no sudoers
  parser, PID 1 asks polkit and forks a fresh service. `sudo` is disabled and
  replaced by `sudo-shim`, which installs a `sudo` that execs run0, so habits
  and scripts still work. The module asserts the shim and real sudo cannot both
  be enabled. With real sudo gone, polkit is the only path to root.
- `persistentAuth.enable = true`: without it every run0 prompts again. The
  generated rule returns `AUTH_ADMIN_KEEP` for the local active session on
  `org.freedesktop.systemd1.manage-units`, caching one approval for
  `Polkitd.ExpirationSeconds`. The password is still required the first time
  (`wheelNeedsPassword` stays true).
- Patched polkit (`polkit-pkexec-terminal.patch`): pkexec normally picks the
  session's GUI agent even from a terminal. The patch registers pkexec's text
  agent when the controlling terminal is a pseudo-terminal, so a terminal
  prompt stays in the terminal; a GUI-launched pkexec has no pty and keeps the
  GUI prompt.
- Systemd tools in a terminal (`run0`, the sudo shim, `systemctl`, `loginctl`,
  ...) start `pkttyagent --fallback`, which loses to the GUI agent and opens a
  window. The `pkttyagent` wrapper in `modules/core/home.nix` drops
  `--fallback`, so the prompt stays on the terminal. It only starts with a
  controlling terminal, so GUI-launched prompts still use `hyprpolkitagent`.

## Services

- `services/gc.nix`: weekly `nix-collect-garbage --delete-older-than 30d`.
  `nix.optimise` in `modules/core/default.nix` deduplicates paths; this only
  deletes generations.
- `services/keyrings.nix`: GNOME Keyring unlocked at login through PAM, for
  Steam/Chromium/network-share credentials. Seahorse (the keyring GUI) is
  deliberately not installed.
