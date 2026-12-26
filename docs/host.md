# Host `nixos` notes

Background moved out of `hosts/nixos/*.nix` and `modules/hardware/*.nix`.

## Assembly (`hosts/nixos/default.nix`)

`default.nix` is the recipe. It imports the machine files (`hardware.nix`,
`filesystems.nix`, `network.nix`, `peripherals.nix`), the host user
(`user.nix`), the chosen feature modules from `modules/` (core, NVIDIA, audio,
Hyprland, Noctalia, gaming, agents, music, apps, services) and
`home-manager.nix`. Each feature line can be dropped or added on its own;
Hyprland imports its theme and session tools, and Steam and games import the
shared gaming base.

- CUDA runs on one GPU: a GTX 1660 SUPER is TU116, compute capability 7.5.
  Without `nixpkgs.config.cudaCapabilities = ["7.5"]`, nixpkgs targets ten
  architectures and cache.nixos.org serves no CUDA build, so every one compiles
  here (the hour-long `llama.cpp` build). Naming one leaves the one that runs.
- `system.stateVersion = "26.05"`.
- `nix-daemon` runs at nice 10 so rebuilds yield to interactive work.
- `nixpkgs.hostPlatform = import ./platform.nix` is the single place the
  architecture is set. An arm64 machine only needs its own hardware modules and
  that file.

## Host user (`hosts/nixos/user.nix`)

`primaryUser = "main"` is the login name every feature module uses for its
`home-manager.users.${config.primaryUser}` block; `modules/core/users.nix`
creates the NixOS account from the option. Personal settings stay here: the
Last.fm username for mpdscribble and the host-only `enp34s0` address toggle
(`hosts/nixos/scripts/ip-toggle.sh` plus its launcher entry). Nothing in a
shared module names the user.

## Home-manager glue (`hosts/nixos/home-manager.nix`)

Enables `home-manager` with `useGlobalPkgs = true` and
`useUserPackages = true`, and passes `inputs` and `localBuild` as extra
arguments. The base profile is `modules/core/home.nix`; feature modules add
their user blocks through `home-manager.users.${config.primaryUser}`.

## Hardware (`hardware.nix`)

Originally produced by `nixos-generate-config`; now hand-maintained, so edit it
directly when disks or partitioning change. `nixos-generate-config
--show-hardware-config` still prints a fresh copy to compare against.

- NVMe disk UUIDs for `/`, `/home` (`subvol=home`), `/nix` (`subvol=nix`) on
  Btrfs; `/boot` vfat (UUID `39D5-25C0`) with `fmask=0077,dmask=0077`.
- initrd modules: `nvme`, `xhci_pci`, `ahci`, `usbhid`, `usb_storage`, `sd_mod`,
  `sr_mod`; kernel module `kvm-amd`.
- `hardware.cpu.amd.updateMicrocode = true` (on by default in nixpkgs; stated
  because the errata matter for this CPU).
- NVMe disks use the `none` I/O scheduler to remove software scheduler
  overhead; other disks keep the kernel default.

## Filesystems (`filesystems.nix`)

- Btrfs mounts for `/`, `/home`, `/nix`: `compress=zstd:1` and `noatime`
  (NixOS merges these with the `subvol=` options in `hardware.nix`).
  `compress-force=zstd:1` is the alternative for maximum space savings.
- Monthly `btrfs.autoScrub` on `/` (covers the whole NVMe).
- `zramSwap.enable = true`.

## Networking (`network.nix`)

- Hostname `nixos`; static IPv4 `192.168.0.136/22` on `enp34s0`, gateway
  `192.168.0.1`, IPv6 from router advertisements (`IPv6AcceptRA = true`).
- `systemd.network.wait-online.enable = false`: the address is static, so boot
  does not wait.
- DNS is IPv4-only (`192.168.0.40` and `.41`). The host has no static IPv6
  address, so the ULA resolvers `fdf9:6341:caa2::40/41` were unreachable and
  only added failed lookups; add an address on that prefix before adding them
  back.

## Peripherals (`peripherals.nix`)

The C-Media USB DAC and the gaming mouse use vendor/product IDs, so these rules
stay with the host instead of `modules/desktop` or `modules/gaming`.

### C-Media DAC

- The DAC reports a hardware mixer that does not work, so WirePlumber's
  soft-mixer makes volume control happen in software. Nothing writes the
  hardware mixer, so the card stays at the level it powers up with (100%) and
  the software slider is forced far down.
- `cmedia-hardware-level` sets the hardware mixer back to 44% whenever the card
  appears, so it survives boots and replugs.
- The level is set in dB (`-21.3dB`), not percent, because the two percentages
  disagree: amixer's percentage is linear over the control's dB range, while
  alsamixer (and PipeWire) show the perceptual curve
  `percentage = gain ** (1/3)`. `-16 dB` is "44%" to amixer but "54%" to
  alsamixer, and 44% on the scale actually looked at is `-21.3 dB` (25% to
  amixer).
- The udev rule fires when the card device exists, sometimes before ALSA has
  created the mixer controls. The unit retries 10 times at 0.5 s instead of
  accepting that first failure. `SuccessExitStatus = [1]` keeps an unplugged
  DAC out of `systemctl --failed`; the udev rule starts the unit again when the
  card appears, and `wantedBy = ["multi-user.target"]` also makes a switch start
  it when the card is already plugged.

### Gaming mouse

- The mouse reports high-resolution wheel events, and small reverse movements
  between detents cause scroll bounce-back. The libinput quirk drops
  `REL_WHEEL_HI_RES` / `REL_HWHEEL_HI_RES` so each detent is one normal wheel
  event. libinput reads quirks at session start: a rebuild needs a relogin or a
  compositor restart.
- `theclicker` reads this mouse and writes `/dev/uinput`, so the user needs
  uaccess ACLs on both. The rule lives in a file numbered below 73 because
  systemd applies uaccess from `73-seat-late.rules`; `99-local.rules` is too
  late. The uinput half is generic and lives in `modules/gaming/autoclicker.nix`.

## Platform (`platform.nix`)

One line, `"x86_64-linux"`, imported by `hosts/nixos/default.nix` and
`flake.nix`. An arm64 machine would change this line.

## NVIDIA (`modules/hardware/nvidia.nix`)

Latest driver branch with the open kernel modules and modesetting.
`hardware.graphics.enable` provides the userspace GL/Vulkan stack (the old
`opengl` option); its 32-bit half `hardware.graphics.enable32Bit` is enabled
with the shared gaming base in `modules/gaming/base.nix`.
