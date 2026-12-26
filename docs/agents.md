# Agent tooling and local LLM notes

Background moved out of `modules/agents/*.nix`. The sandbox boundary itself is
described in the "Sandboxed agent" section of `README.md` and in
`modules/agents/freebuff-box.sh`.

## Freebuff sandbox (`modules/agents/freebuff.nix`)

- `freebuff` comes from the `llm-agents` flake input.
- `freebuff-seccomp-filter` compiles `seccomp-filter.c` once at build time with
  libseccomp and exports a classic-BPF deny-list for `bwrap --seccomp`. Building
  it here keeps the wrapper free of a compile step at runtime and pins the
  filter to the system generation.
- `freebuff-box` interpolates the freebuff binary, the filter and the two shell
  libraries (`freebuff-share.sh`, `freebuff-notify.sh`) instead of looking them
  up on PATH, so the wrapper works in any shell. What it keeps and hides is
  documented in `freebuff-box.sh` itself.
- `freebuff` (the wrapper) is the sandbox in every shell, script and desktop
  entry. An alias only covered nushell, so bash or a launcher started the raw
  binary with the real home directory. `freebuff-raw` stays reachable for the
  unsandboxed binary.
- `nix-index-database` (`modules/agents/nix-index.nix`) provides the prebuilt
  index for `nix-locate` and command-not-found without building it here. Its
  module enables `programs.nix-index` and disables command-not-found, which
  cannot work from a flake anyway (it needs `programs.sqlite` from channel
  tarballs).
- System tools: `alejandra`, `nix-output-monitor`.

## Local LLM (`modules/agents/llm.nix`)

- `llama-cpp-cuda` is nixpkgs' CUDA override of `llama-cpp`, so no global
  `nixpkgs.config.cudaSupport` is needed (that flag rebuilds every package that
  reads it; this builds only the one). No CUDA build is served by
  cache.nixos.org (unfree EULA), so it compiles after every nixpkgs bump; that
  is why `hosts/nixos/default.nix` narrows CUDA to the GPU's single compute
  capability instead of nixpkgs' ten.
- The local source build opts in to `localBuild` (mold + 32 KiB tcache); it
  does not preload mimalloc because that crashes nvcc's `cicc`.
- Weights are deliberately not in the store (5–6 GB each, changing without
  this config), so the launcher only looks them up in `$LLM_MODELS ~/Models`.
- `llm` is a wrapper around `modules/agents/scripts/llm.sh`; on PATH because a
  model is started from a terminal rather than a keybind. The module also links
  the script into `~/.scripts`.

## Sandboxed agent

Moved from the old README section.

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
`freebuff-music` (`modules/core/shell.nix`) sets that same list for one launch.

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
