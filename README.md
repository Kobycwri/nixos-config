# nixos-config

Single-host NixOS flake (`nixosConfigurations.nixos`) with home-manager managing
the `main` user. Everything about the machine is described here; the only state
outside the store is `/home`, the bootloader, `/etc/nix/access-tokens.conf` and
the `main` account's password. `users.users.main.hashedPassword` is deliberately
left unset and the password is set with `passwd` at runtime, so a rebuild cannot
reset it or commit a hash to the repo.

Agent-facing rules for working in this repo live in [AGENTS.md](AGENTS.md).
Long background and history live in [docs/](docs/); config files keep only short
"why" comments and point there.

## How the pieces fit together

```
flake.nix                     inputs, nixosConfigurations.nixos, repo tooling
└── hosts/nixos/              this machine's recipe
    ├── hardware.nix          disks, UUIDs, kernel modules
    ├── filesystems.nix       Btrfs options, zram, scrub
    ├── network.nix           hostname, interface, static address, DNS, no wait-online
    ├── peripherals.nix       C-Media DAC rules, gaming-mouse access and wheel quirk
    ├── platform.nix          the architecture (read by flake.nix too)
    ├── user.nix              primaryUser (login name) and personal settings
    ├── home-manager.nix      turns home-manager on
    └── default.nix           the recipe: imports the host files and features below
        └── modules/<area>/   feature modules that would survive a move to new hardware
```

- **`hosts/<host>/`** is the only place that names this hardware or user.
  `user.nix` sets `primaryUser` (here `main`) and holds personal or host-only
  settings (the Last.fm username and the wired-address toggle). Copying the
  directory, changing `platform.nix`, `user.nix` and the feature import list is
  what targeting a second machine or user would take; feature modules stay
  shared.
- **`modules/`** is one tree of features (core, hardware, desktop, gaming,
  agents, apps, music, services). A feature file holds its system settings and,
  when it needs user settings, a `home-manager.users.<primaryUser>` block; the
  login name is never written in a shared module, so the same file follows
  whichever user the host declares.
- **The recipe is the import list in `hosts/nixos/default.nix`.** Each line is a
  feature you can drop or add: audio, Hyprland, shell parts, Steam, games,
  freebuff, the local LLM, browsers, coding, music, and so on. Hyprland imports
  its theme and session tools; Steam and games import the shared gaming base.
- **`docs/`** holds the long background, history and incident notes that used
  to sit in config comments.

## Layout

```
flake.nix              inputs + outputs (nixosConfigurations, checks, devShells)
hosts/nixos/           machine recipe: hardware, filesystems, network, peripherals,
                       user.nix (primaryUser + personal config), home-manager.nix
modules/
  core/                Nix settings, boot, locale, networking, shell (+ nushell), users
                       and the base user profile (home.nix)
  hardware/            nvidia.nix (GPU drivers)
  desktop/             audio, themes + stylix, Hyprland (+ hyprland.lua), session
                       tools and scripts/, shell parts (bar, notifications,
                       launcher, lock, idle, wallpaper, clipboard history)
  gaming/              base (Proton, GameMode, gamescope, MangoHud), steam, games,
                       autoclicker + scripts/, amethyst, fleasion
  agents/              freebuff (+ box/filter), nix-index, llm + scripts/
  apps/                browsers, protonvpn + scripts/, coding, cli, kari, yapfast (+ patches)
  music/               MPD/beets/blissify + scripts/ and patch
  services/            gc, keyrings
docs/                  background notes (user, host, core, desktop, gaming, music,
                       agents, scripts, flake)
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
scripts/test-scripts.sh  pure-logic, stub-driven music and desktop flows and static-list tests (tag cleaners, PNG, shares, notify watcher, worktree helper; run by check.sh)
scripts/untracked.sh   intent-to-add helpers shared by check.sh and nix-eval.sh
.githooks/pre-commit   fast lint of staged files (opt in per clone)
.github/workflows/     CI: the fast half of check.sh on every push and PR
```

## Docs

| Area | Where |
| --- | --- |
| flake inputs, local builds, checks, devShells | [docs/flake.md](docs/flake.md) |
| host hardware, filesystems, network, peripherals, NVIDIA | [docs/host.md](docs/host.md) |
| core modules, boot, networking, nushell, elevation, services | [docs/core.md](docs/core.md) |
| audio, stylix, Hyprland, session tools, shell parts | [docs/desktop.md](docs/desktop.md) |
| Steam, Proton, SLSsteam, ASSella, Fleasion, GameMode, autoclicker, Amethyst | [docs/gaming.md](docs/gaming.md) |
| MPD, beets, scrobbling, blissify, retagging | [docs/music.md](docs/music.md) |
| freebuff sandbox, nix-index, local LLM | [docs/agents.md](docs/agents.md) |
| host user, base profile, apps, browsers, Proton VPN, coding, script linking | [docs/user.md](docs/user.md) |
| helper scripts (screenshots, recorder, desktop pickers/toasts, IP toggle, Proton VPN) | [docs/scripts.md](docs/scripts.md) |

What lives where: `modules/core` (Nix settings, boot, locale, networking, shell
+ nushell, users, base user profile); `modules/hardware/nvidia.nix`;
`modules/desktop` (audio, themes/stylix, Hyprland + `hyprland.lua`, session
tools, shell parts); `modules/gaming` (base Proton/GameMode/gamescope/MangoHud,
Steam + ASSella, launchers, autoclicker, Amethyst, Fleasion);
`modules/agents` (freebuff,
nix-index, local LLM); `modules/apps` (browsers, Proton VPN, coding, CLI tools, kari,
yapfast); `modules/music` (MPD/beets/blissify); `modules/services` (keyrings,
GC). Packages this repo compiles locally opt into mold and a 32 KiB tcache during
the build (`localBuild`); see [docs/flake.md](docs/flake.md).

## Inputs

All inputs are pinned in `flake.lock`. Only two keep their own `nixpkgs`:
`chaotic` (its cache is built against its own nixpkgs, which keeps the CachyOS
kernel and Proton off local compiles) and `yapfast` (no cache and a large Rust
tree). Everything else follows the root `nixpkgs`: `home-manager`, `stylix`,
`llm-agents`, `nix-index-database`, `quadra`, `nightcap`, `nightcap-android`,
`sls-steam` and `roblox-launcher`. `roblox-launcher` is the local git project
at `~/Projects/roblox-launcher`
(`git+file:///home/main/Projects/roblox-launcher?ref=main`); only committed
files on `main` are used. Commit there, then run
`nix flake update roblox-launcher` to move the lock.
ASSella is not an input: `modules/gaming/steam.nix` fetches and wraps its
pinned release AppImage directly. Fleasion is not an input either:
`modules/gaming/fleasion.nix` fetches its pinned Linux release binary directly.
Kari is handled the same way in `modules/apps/kari.nix`.

Update selectively: `nix flake update nixpkgs` bumps the root package set and
everything that follows it; `chaotic`, `yapfast` and `roblox-launcher` only move
when named. A bare `nix flake update` defeats the pins. More detail in
[docs/flake.md](docs/flake.md).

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

- Each feature links the scripts in its own `scripts/` directory into
  `~/.scripts/<name>` from its `home-manager.users.<primaryUser>` block; the
  host's own `hosts/nixos/user.nix` links `hosts/nixos/scripts/ip-toggle.sh`.
  Add a script to the feature that uses it, `git add` it (a flake only sees
  tracked files, so an untracked script silently disappears from the profile
  even though `check.sh` intent-adds it for its own run) and `chmod +x` it (the
  store keeps the source mode; `scripts/check.sh` fails without it), then
  reference it by absolute path.
  - `modules/desktop/scripts/`: `bar-status.sh`, `clipboard-history.sh`,
    `gammarelay.sh`, `gsr-clip.sh`, `gsr-common.sh`, `gsr-toggle.sh`,
    `media-osd.sh`, `music-note.png`, `now-playing.sh`, `player-shift.sh`,
    `power-menu.sh`, `screenshot-common.sh`, `screenshot-full.sh`,
    `screenshot-region-body.sh`, `screenshot-region.sh`,
    `screenshot-window.sh`, `side-peek.sh`, `volume.sh`.
  - `modules/music/scripts/`: `blissify-sync.sh`, `music-common.sh`,
    `music-fetch.sh`, `music-retag.sh`.
  - `modules/apps/scripts/protonvpn.sh`, `modules/agents/scripts/llm.sh`,
    `modules/gaming/scripts/theclicker-toggle.sh` and
    `hosts/nixos/scripts/ip-toggle.sh`.
  What each one does is in [docs/scripts.md](docs/scripts.md).
  `scripts/check.sh` fails when a `$HOME/.scripts/*.sh` path named in
  `hyprland.lua` has no matching file under `modules/*/scripts/` or
  `hosts/*/scripts/`, and when the monitor in `hyprland.lua` and `gsr_monitor`
  in `modules/desktop/scripts/gsr-common.sh` disagree.
- `modules/desktop/hyprland.lua` is read as an opaque string, so Nix cannot
  typecheck it; the `lua` check in `flake.nix` runs `Hyprland --verify-config`
  on every `.lua` under `modules/`, which catches a misspelled `hl.*` call, an
  unknown config key and a bad argument as well as a syntax error. Only a
  running session can apply an edit, so `scripts/check-session.sh` reloads it
  and prints `hyprctl configerrors`; it refuses to run without
  `HYPRLAND_INSTANCE_SIGNATURE`, and is kept out of `check.sh` so a check never
  reloads the compositor the user is working in.

## Sandboxed agent

`freebuff` runs in a bubblewrap sandbox (`freebuff-box`, installed as the
`freebuff` command) with a seccomp deny-list, a throwaway home, no session bus
or keyring, and read-only `/`. The unsandboxed binary is `freebuff-raw`. The
full boundary, the writable paths, the `FREEBUFF_BOX_SHARE` opt-in and the
known limits are in [docs/agents.md](docs/agents.md#sandboxed-agent).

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
./scripts/check.sh --only monitor  # one stage: scripts, keybinds, monitor,
                              # format, eval, warnings, checks, dry-build

# Everything at once: script parsing and tests, keybind script paths, monitor
# consistency, formatting, evaluation, the checks (lint, shellcheck, shellformat,
# workflows, lua) and the dry-build (--fast stops before the dry-build). --ci
# skips the lua check, as GitHub Actions does. Marks untracked
# .nix/.sh/.lua/.yaml/.c/.patch/.png files intent-to-add first, since
# Nix ignores them otherwise, and removes the marks it created on exit (content another agent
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
# modes, the desktop units, hyprctl configerrors, an NVIDIA kernel-module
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

`nix flake check` also builds the system derivation
(`checks.<system>.toplevel`) and the other checks (formatting, shellformat,
lint, shellcheck, workflows, lua).

## Editing notes

- Format with `alejandra .` for Nix and `nix develop --command shfmt -w .` for
  the scripts (the `formatting` and `shellformat` checks fail otherwise).
- Where a setting goes: if it is tied to this machine's hardware or network, it
  belongs in `hosts/nixos/`; if it is personal to the host user (login name,
  accounts, host-only scripts or launchers), in `hosts/nixos/user.nix`. A
  feature belongs in `modules/<area>/<feature>.nix`: its system settings at the
  top and its user settings in a `home-manager.users.${config.primaryUser}`
  block (shared modules never write a user name). Add the feature's line to the
  recipe in `hosts/nixos/default.nix`.
- Comments: keep only short "why" comments (1–3 lines) next to the code. Long
  background, history and incident notes go in the right `docs/<topic>.md`;
  add `# Background: docs/<topic>.md` at the top of the file instead of a long
  block.
- No AI attribution: no "Generated with Codebuff" in replies, no
  `Co-Authored-By: Codebuff` in commits.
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
  The runner is weak, so the expensive work is local only: the dry-build and
  the `lua` check (a 1.2 GiB Hyprland closure). `--ci` leaves `lua` out, but
  `nix flake check --no-build` still evaluates it, and `.#ci` omits `nix-index`,
  which is not in cache.nixos.org and so would compile on every cold runner.
- Check options against this flake, never `nixos-option`:
  `nix eval .#nixosConfigurations.nixos.options.<path>.description`
