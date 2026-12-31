# Gaming notes

Background moved out of `modules/gaming/*.nix` and the old home-manager
profile files. `base.nix` is the shared Proton/game runtime; `steam.nix` and
`games.nix` both import it and attach their user settings through
`home-manager.users.${config.primaryUser}`.

## Steam (`modules/gaming/steam.nix`)

- Steam comes from nixpkgs, overridden to load SLSsteam through
  `extraEnv.LD_AUDIT = "${slsSteam}/SLSsteam.so"`. SLSsteam hooks the Steam
  client.
- SLSsteam is the `sls-steam` flake input. It compiles locally, so it opts in to
  `localBuild` (mold flag unused: its Makefile hardcodes `g++` and linker flags).
  A local patch (`sls-steam-no-notifications.patch`) makes its logger skip
  desktop notifications so SLSsteam and its Lua plugins stay quiet without
  touching the `config.yaml` ASSella manages.
- Steam runs inside an FHS that only includes packages from its own closure, so
  Chromium cannot find the Catppuccin cursor theme from the home profile
  (nixpkgs#437281). The module appends `config.stylix.cursor.package` to
  `extraPackages` so it is under `/share/icons` there; `lib.mkAfter` keeps the
  module's font packages in the list.
- User side (`home-manager.users.${config.primaryUser}`):
  - `~/.local/share/SLSsteam/SLSsteam.so` links to the same notification-patched
    store binary. ASSella does not read Steam's `LD_AUDIT`; it only detects
    SLSsteam at that path and treats a path under `/nix/store` as Nix-managed
    instead of offering the Headcrab installer (unsupported on NixOS).
  - `steamnetsock-patch` (built from a pinned source revision: `yesyes0649`,
    rev `debc68203bee5bad0f8740a7aefa0e988b951d8d`, update rev and hash
    together) is installed on every switch at
    `~/.config/SLSsteam/tools/netsock/netsock.so`, where ASSella's Netsock
    launch option loads it. Headcrab's installer downloads the same file, and
    ASSella's own copy was missing, leaving the launch line pointing at
    nothing; this profile replaces Headcrab.
  - No declarative ACCELA config (ASSella manages its own settings).
  - Activation makes the old read-only ACCELA `steam_headers.db` writable
    (legacy root path and `~/.local/share/ACCELA/db/steam_headers.db`, and the
    `db/` directory). The old ACCELA AppImage shipped it 0444, and both ACCELA
    and ASSella copy or move it with `copy2`/`move`, keeping that mode; every
    cache write then failed with "attempt to write a readonly database".

## Launchers and tools

The non-Steam launchers (Prism, Heroic, faugus-launcher, Quadra, both Nightcap
clients, Roblox Launcher and osu!lazer) live in `modules/gaming/games.nix`;
ASSella is in `steam.nix`.

- ASSella, the maintained fork of ACCELA, has no flake or nixpkgs package:
  fetch its pinned release AppImage and wrap it in an FHS like the old
  enter-the-wired ACCELA package. The AppImage carries its own Python/Qt
  runtime; `xcb-util-cursor` and `zstd` are the libraries Qt needs from outside.
  It downloads Steam depots and registers the games in the Steam library
  through SLSsteam (restart Steam after an install); faugus-launcher stays for
  non-Steam games. It needs a Hubcap API key or manifest ZIPs.
- Heroic, Prism and faugus-launcher cover non-Steam games. No Wine or
  winetricks: Proton (through Steam, Heroic and faugus-launcher) is the only way
  Windows games run here; re-add both if a plain Wine prefix is ever needed.
- Quadra compiles locally, so it uses `localBuild`.
- Both Nightcap editions: the Mac client keeps state under `~/.config/nightcap`
  and `~/.local/share/nightcap`; the Android one (binary `mocktail`) uses
  `~/.config/mocktail` and `~/.local/share/mocktail`, so they coexist.
  `games.nix` rewrites their desktop entries to `Name=Nightcap (Mac)` and
  `Name=Nightcap (Android)` (the Studio entry stays `Nightcap Studio`) so
  Fuzzel can tell the launchers apart.
- Roblox Launcher is its own flake project at `~/Projects/roblox-launcher`
  (local git input `git+file:///home/main/Projects/roblox-launcher?ref=main`;
  commit there, then run `nix flake update roblox-launcher` here). `games.nix`
  installs `inputs.roblox-launcher.packages.<system>.default` into the user
  profile; the
  native GTK4/libadwaita app signs in with the browser cookie and starts games
  in Nightcap. Features, API endpoints, storage paths and limits live in the
  project's `README.md`; its agent rules are in `AGENTS.md`. Undo: drop the
  `roblox-launcher` input from `flake.nix`, the `robloxLauncher` binding and
  `home.packages` entry in `games.nix`, and the state under
  `~/.config/roblox-launcher` and `~/.cache/roblox-launcher`.
- Both clients show their sign-in and browser windows through a short-lived
  WebKitGTK helper (`nightcap_webview_helper` / `mocktail_webview_helper`).
  Destroying a GTK4 web view leaves its web process running (WebKit bug 333249;
  the fix is not in a release yet), and WebKit child processes quit only when
  they notice the helper exited. `games.nix` replaces `bin/nightcap` and
  `bin/mocktail` with wrappers that point `NIGHTCAP_WEBVIEW_HELPER` /
  `MOCKTAIL_WEBVIEW_HELPER` at a wrapper around the real helper; it marks the
  helper's environment and, when the helper exits, kills any leftover process
  with that marker. The wrapper kills with SIGKILL after the helper is gone
  (safe: the UI process has exited) and does not patch either app. Undo: drop
  `nightcapApp`/`mocktailApp` in `games.nix` and install the two packages
  directly.
- osu!lazer is `osu-lazer-bin`, the release AppImage: the source build has no
  score submission or multiplayer.
- `hardware.graphics.enable32Bit = true` for 32-bit game libraries.

## Proton and kernel (`modules/gaming/base.nix`)

The shared gaming base is imported by both `steam.nix` and `games.nix`:

- Proton-CachyOS (chaotic input; `x86_64_v3` build when the CPU has AVX2, the
  generic build is the fallback so the profile evaluates on older CPUs) is
  linked into `~/.local/share/Steam/compatibilitytools.d/`. None of Steam,
  faugus-launcher or Heroic can be pointed at an existing Proton tree, so one
  shared copy is linked instead of each launcher downloading its own.
- 32-bit graphics (`hardware.graphics.enable32Bit`) are enabled here.
- `PROTON_ENABLE_WAYLAND = "1"` in the session: Proton-CachyOS uses Wine's
  Wayland driver; XWayland stays enabled for X11-only apps. A launch can
  override with `PROTON_ENABLE_WAYLAND=0`.
- Proton 11 uses NTSync when `/dev/ntsync` exists and falls back to
  FSync/ESync. The CachyOS kernel builds it as a module (`CONFIG_NTSYNC=m`)
  with no autoload alias, so `boot.kernelModules = ["ntsync"]` loads it at
  boot. A launch can opt out with `PROTON_NO_NTSYNC=1`.

## GameMode (`modules/gaming/base.nix`)

`renice = 10` and `desiredgov = "performance"` raise the game above the desktop
and pin the CPU to the performance governor (the previous governor is restored
afterwards). The GPU section is not set: its NVIDIA options need an X11 display
with Coolbits, which Wayland does not provide, and the card boosts on its own
during a game.

## Gamescope

- No `capSysNice`: its security wrapper cannot gain the file capability inside
  Nightcap's bubblewrap FHS, so gamescope dies at once. GameMode already raises
  the game's priority.
- `enableWsi = true` adds `gamescope-wsi` (32- and 64-bit) to the Vulkan layer
  stack so Vulkan games present directly to gamescope. On NVIDIA it needs the
  explicit-sync patch below; without it, upscaling with WSI crashes gamescope.
- Default 1080p internal image integer-scaled to the 4K panel in fullscreen
  (`-w 1920 -h 1080 -W 3840 -H 2160 -S integer -f`). A launch can override size
  or scale flags, but `-f` stays on.
- `gamescope-cursor-scale.patch` is a backport of upstream PR #2638
  (proportional cursor scaling and resize at upload; open, not merged).
  gamescope 3.17.3 floors the `--cursor-scale-height` ratio and never shrinks
  a nested cursor, so a small bitmap cursor kept its own pixel size whatever
  the flag said. Nightcap's Roblox cursor is 64×64 with the arrow only 17×24
  px inside it, so it stayed tiny. The backport scales 1x client bitmaps (64
  px and under) by `output height / cursor-scale-height` relative to their own
  size, and themed cursors to the 36 px base times that ratio. On this
  3840×2160 screen at scale 1.5, `--cursor-scale-height 1440` gives 1.5×: the
  Roblox cursor becomes 96 px (arrow about 26×36 px), and Nightcap's SDL theme
  cursor (the 32 px image, same as the desktop cursor's) becomes 48 px (arrow
  about 29×38 px). `1080` gives 2× (128 px and 64 px), `1620` gives 1.33×
  (85 px and 43 px). The flag only has this effect when gamescope draws the
  cursor itself (for example with `--force-grab-cursor`), and gamescope sets
  `XCURSOR_SIZE` to 256 for the game while it is set. The patched package
  compiles locally on switch; drop the patch when PR #2638 is in a release.
- `gamescope-mouse-speed.patch` is a backport of upstream PR #2442 (open, not
  merged; "match desktop mouse speed in relative mode"). With
  `--force-grab-cursor`, gamescope 3.17.3 moves its cursor by the raw mouse
  delta inside the 1920×1080 image, so on this 4K screen at scale 1.5 the
  cursor moves 4/3 as fast as the desktop pointer (upstream issue #196). The
  backport makes the visible cursor use the host's accelerated movement and
  output scale, and scales it to the focused window, so it moves at desktop
  speed. Camera look (shift lock, right-click drag) keeps the raw relative
  movement, so Roblox sensitivity does not change.
  `--ignore-mouse-acceleration` restores the old behaviour. Drop the patch
  when PR #2442 is in a release.
- `gamescope-explicit-sync.patch` is a backport of upstream PR #1841 (open,
  not merged; "Refactor timeline synchronization") to gamescope 3.17.3.
  Gamescope imports DRM syncobj file descriptors as Vulkan timeline
  semaphores with `VK_EXTERNAL_SEMAPHORE_HANDLE_TYPE_OPAQUE_FD_BIT`. That works
  on Mesa, but the NVIDIA driver rejects the import: `SyncobjFdToHandle failed`
  and `vkImportSemaphoreFdKHR failed (VkResult: -3)` in the journal, then a
  SIGSEGV in `CVulkanDevice::submitInternal`. It happens in nested Wayland
  with upscaling (for example FSR) when a Vulkan game uses the Gamescope WSI
  layer. The backport uses DRM sync files and binary Vulkan semaphores
  (`VK_EXTERNAL_SEMAPHORE_HANDLE_TYPE_SYNC_FD_BIT`) instead, so the import
  works on NVIDIA. This replaces the old workaround `ENABLE_GAMESCOPE_WSI=0`
  in launch options; WSI can stay on. Drop the patch when PR #1841 is in a
  release.
- `gamescope-keyboard-repeat.patch` is a backport of upstream PR #2526 (open,
  not merged). Gamescope 3.17.3 ignores the host's keyboard repeat settings
  and hardcodes 25 keys per second after a 600 ms delay for its Wayland
  clients (upstream issue #2510). Hyprland sends its own settings: 40 keys
  per second after 250 ms here. The backport makes the nested Wayland backend
  forward the host's repeat settings to both keyboards, so held keys repeat
  like on the desktop, and adds `--keyboard-repeat-rate` and
  `--keyboard-repeat-delay` flags to override them. Drop the patch when
  PR #2526 is in a release.

## Autoclicker (`modules/gaming/autoclicker.nix`)

`theclicker` (packaged in `modules/gaming/autoclicker.nix`, toggled by
`modules/gaming/scripts/theclicker-toggle.sh`, linked as
`~/.scripts/theclicker-toggle.sh`) reads the mouse and writes `/dev/uinput`, so
the user needs uaccess on both. `hardware.uinput.enable = true` and a udev rule
numbered `70-uinput-uaccess.rules` (below 73, when systemd applies uaccess);
the mouse-specific half lives in `hosts/nixos/peripherals.nix`.

## Amethyst Mod Manager (`modules/gaming/amethyst.nix`)

Linux-native mod manager from nixpkgs. Declaring the NXM handler here keeps
Nexus "Mod Manager Download" links working after a switch instead of depending
on the handler files Amethyst writes into home. The desktop file name and
contents match what Amethyst's `nxm_handler.py` writes, so its startup check
leaves the managed copy in place. Settings live in
`~/.config/AmethystModManager`; mods default to `~/Games/Amethyst`.

## Fleasion (`modules/gaming/fleasion.nix`)

- No nixpkgs package and no upstream flake: `fleasion.nix` fetches the pinned
  Linux release file (a PyInstaller one-file bundle, GPL-3.0) by version and
  hash. Update it by changing those two values.
- The bundle carries Python, PySide6/Qt and most xcb libs, but loads GL, EGL,
  fontconfig, PortAudio, wayland and three xcb libs from the host. Those are
  added to `programs.nix-ld.libraries`: the app's own desktop launcher and its
  restarts run the store binary directly, so a wrapper's `LD_LIBRARY_PATH`
  would be skipped.
- Installed in the user profile (`home.packages`); settings, presets and logs
  live in `~/.config/Fleasion`.
- Default Env Proxy mode leaves `/etc/hosts` alone. Hosts File mode cannot
  write the generated `/etc/hosts`, and the app shows the declarative NixOS
  guidance instead; the privileged helper it installs with `pkexec` lives
  outside the store and is not managed here.
- The host keeps Yama `kernel.yama.ptrace_scope = 1`. Fleasion reads the
  Roblox Player's memory for TLS keys and warns when that is blocked; launch
  Roblox through Fleasion, or set the sysctl (it lowers process isolation).
