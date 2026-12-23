#!/usr/bin/env bash
# freebuff-box: run freebuff inside a bubblewrap sandbox.
#
# The agent, and every shell command it starts, sees an empty /home, no
# removable or network mounts, no user session (/run/user) and no root files.
# /nix stays readable so `nix develop`, direnv and the store keep working, and
# the only host paths writable by default are the directory the wrapper was
# started in, the sandbox home and freebuff's own config directory.
#
# The sandbox home lives at ~/.local/share/freebuff-sandbox-home and is bound
# *over* $HOME. bwrap resolves bind sources against the host root, not the new
# tree, so that source still works after /home has been replaced by a tmpfs.
#
# freebuff's own state (~/.config/manicode: login, settings, project trust and
# session history) is bound through from the host rather than copied, so a
# sandboxed run resumes the same chats and remembers MCP trust already granted,
# and anything granted inside the sandbox is there on the host afterwards.
#
# A host-side watcher (freebuff-notify.sh) follows this run's chat log there and
# sends a desktop notification when a model finishes a turn. The sandbox has no
# session bus, so the watcher runs outside bwrap; the sandbox's own hostname
# (--hostname below) marks which log lines belong to this run.
#
# A run that needs data outside the project can opt in for that launch:
# FREEBUFF_BOX_SHARE holds whitespace-separated absolute paths (newlines are
# whitespace too; a path containing a space cannot be expressed), each bound
# read-write in addition to the project directory. Nothing is shared unless it
# is named, and a path that is /, or that would put the home tree, the sandbox
# home, freebuff's own state or a masked root back within reach, is refused.
#
# On top of the namespaces, bwrap installs a seccomp deny-list (compiled from
# seccomp-filter.c) in the sandboxed process just before it execs freebuff. It
# is a deny-list because an allowlist breaks real toolchains; what it removes
# is ptrace, BPF, perf, io_uring, userfaultfd, keyctl, module loading and
# mount (including the new mount API), setns and chroot, all of which a coding
# agent never needs. The filter does
# not cover bwrap's own setup, which is why the sandbox can still be built.
#
# What this does not protect: the project directory itself. Anything the agent
# leaves behind (a git hook, a Makefile) runs unsandboxed the next time you use
# it from the host, and the nix daemon socket is still reachable so that
# `nix develop` works. Both are deliberate; see README.md.

readonly host_home="${HOME:?HOME must be set}"
# pwd -P, not $PWD: this path is both a bind source and its mountpoint, and a
# logical path with a symlinked component would name a directory that does not
# exist in the sandbox tree.
project_dir=$(pwd -P)
readonly project_dir
readonly freebuff_bin="@freebuff@"
readonly seccomp_filter="@seccomp_filter@"
readonly sandbox_home="${XDG_DATA_HOME:-${host_home}/.local/share}/freebuff-sandbox-home"
# Freebuff writes the hostname on every chat log line, so a per-run hostname
# lets the notifier tell this sandbox's lines from another pane's.
readonly freebuff_hostname="freebuff-$$"
project_name=$(basename -- "${project_dir}")
readonly project_name

# The share parser, refusal rules and masked-root list live in
# freebuff-share.sh so scripts/test-scripts.sh and scripts/check-sandbox.sh
# exercise the same code this wrapper runs. Its contents are spliced in here at
# build time rather than sourced, because the wrapper's shellcheck check cannot
# follow a store path and would fail the build.
@share_lib@
@notify_lib@

if [ "${project_dir}" = "/" ] || [ "${project_dir}" = "${host_home}" ]; then
	printf '[freebuff-box] refusing to run in %s\n' "${project_dir}" >&2
	printf '[freebuff-box] start it inside the project you want to expose\n' >&2
	exit 2
fi

# An ancestor of ${host_home} is the same mistake by another route: the project
# bind is applied after the tmpfs that hides the home tree, so starting in /home
# (or $HOME/..) would put the real home directory back.
case "${host_home}/" in
"${project_dir}"/*)
	printf '[freebuff-box] refusing to run in %s: it contains %s\n' "${project_dir}" "${host_home}" >&2
	printf '[freebuff-box] start it inside the project you want to expose\n' >&2
	exit 2
	;;
esac

# The project bind is applied after the tmpfs entries, so starting in one of
# those trees (or an ancestor) would put it back within reach. /run includes
# /run/user, where the session bus and compositor sockets live; the others are
# masked on purpose. The list comes from freebuff-share.sh so the refusal and
# share rules cannot drift.
while IFS= read -r masked_root; do
	case "${masked_root}/" in
	"${project_dir}"/*)
		printf '[freebuff-box] refusing to run in %s: it contains %s\n' "${project_dir}" "${masked_root}" >&2
		printf '[freebuff-box] start it inside the project you want to expose\n' >&2
		exit 2
		;;
	esac
done < <(masked_roots)

# The sandbox home is the only state that survives a run, so it also carries
# the git identity. Agent state is not copied into it; it is bound through
# below, which is what keeps history and trust continuous with the host.
mkdir -p "${sandbox_home}/.config/manicode" "${sandbox_home}/.xdg-runtime"
chmod 700 "${sandbox_home}/.xdg-runtime"

readonly freebuff_state="${host_home}/.config/manicode"
mkdir -p "${freebuff_state}"

# Only the two author fields. A host ~/.gitconfig can also hold credential
# helpers and includeIf paths, which would point the sandbox back at the real
# home, so it is read outside the sandbox and rewritten field by field.
readonly sandbox_gitconfig="${sandbox_home}/.gitconfig"
if [ ! -e "${sandbox_gitconfig}" ]; then
	git_name=$(git config --global --get user.name || true)
	git_email=$(git config --global --get user.email || true)
	if [ -n "${git_name}" ]; then
		git config --file "${sandbox_gitconfig}" user.name "${git_name}"
	fi
	if [ -n "${git_email}" ]; then
		git config --file "${sandbox_gitconfig}" user.email "${git_email}"
	fi
fi

# Opt-in host paths, for one launch.
shares=()
share_args=()
parse_shares "${FREEBUFF_BOX_SHARE:-}" "${host_home}" "${sandbox_home}" "${freebuff_state}" || exit 2

# Freebuff's startup fingerprint runs `hostname -f`, and glibc resolves the
# sandbox hostname through /etc/hosts. A per-run name without an entry falls
# through to DNS and stalls startup for about 4 s, so each run gets its own
# hosts file with its name mapped to loopback. Old ones are removed here when
# their wrapper pid is gone, and the live one goes away with the sandbox.
readonly sandbox_hosts="${sandbox_home}/.xdg-runtime/hosts.$$"
for stale_hosts in "${sandbox_home}/.xdg-runtime"/hosts.*; do
	[ -f "${stale_hosts}" ] || continue
	kill -0 "${stale_hosts##*.}" 2>/dev/null || rm -f -- "${stale_hosts}"
done
{
	cat /etc/hosts
	printf '127.0.0.2 %s\n' "${freebuff_hostname}"
} >"${sandbox_hosts}"
# NixOS makes /etc/hosts a symlink into the store, and bubblewrap refuses to
# mount on a symlink destination. Bind the per-run file over the resolved
# target instead; /etc/hosts still follows its symlinks to that file.
hosts_target=$(readlink -f /etc/hosts)
readonly hosts_target

# --new-session is deliberately not passed. It calls setsid() and drops the
# controlling terminal, so the kernel never sends SIGWINCH: a full-screen TUI
# such as freebuff keeps its launch size after the terminal is resized. The
# seccomp filter denies the TIOCSTI ioctl instead, which closes the terminal
# injection escape --new-session exists to block (CVE-2017-5226).
args=(
	--die-with-parent
	--unshare-all
	--share-net
	--hostname "${freebuff_hostname}"
	--cap-drop ALL
	--ro-bind / /
	--ro-bind "${sandbox_hosts}" "${hosts_target}"
	# /run holds the host system bus socket, so it is replaced rather than bound:
	# a tmpfs there alone would also break DNS and setuid tools, so the handful of
	# NixOS paths that are safe to read are bound back in below.
	--tmpfs /run
	--dev /dev
	--proc /proc
)

# Each path is checked first, because a bind or tmpfs on a missing mountpoint
# aborts bwrap and these do not all exist on every machine. /run/user and
# /run/media need no entry of their own now: the tmpfs on /run has already
# removed them. Two of these are symlinks into /nix/store; /nix is bound too, so
# they resolve inside the sandbox whether bwrap binds the link or its target.
# /run/nscd is deliberately not bound: glibc's files lookup would ask the host
# nscd and get the host /etc/hosts, hiding the per-run hostname entry.
for exposed in /run/current-system /run/booted-system /run/opengl-driver /run/wrappers /run/systemd/resolve; do
	if [ -e "${exposed}" ]; then
		args+=(--ro-bind "${exposed}" "${exposed}")
	fi
done

# Everything below hides host data. Resolv.conf still works because it points
# into /run/systemd/resolve, which is bound above.
home_parent="$(dirname -- "${host_home}")"
readonly home_parent
if [ "${home_parent}" != "/" ]; then
	args+=(--tmpfs "${home_parent}")
fi
while IFS= read -r masked; do
	# /run is replaced by its own small tmpfs above.
	[ "${masked}" = /run ] && continue
	if [ -d "${masked}" ]; then
		args+=(--tmpfs "${masked}")
	fi
done < <(masked_roots)

args+=(
	--bind "${sandbox_home}" "${host_home}"
	--bind "${freebuff_state}" "${freebuff_state}"
	--bind "${project_dir}" "${project_dir}"
	"${share_args[@]}"
	--chdir "${project_dir}"
	--setenv HOME "${host_home}"
	--setenv TMPDIR /tmp
	--setenv XDG_RUNTIME_DIR "${host_home}/.xdg-runtime"
)

# The session variables would otherwise be inherited: some point at sockets that
# are masked, and the marker variables make a program believe a session exists,
# so it fails late and confusingly instead of falling back to no display.
# XDG_RUNTIME_DIR above is the sandbox-local directory, not the host's:
# ${sandbox_home} is mounted *at* ${host_home}.
for unset_var in \
	SSH_AUTH_SOCK SSH_AGENT_PID GPG_AGENT_INFO \
	DBUS_SESSION_BUS_ADDRESS WAYLAND_DISPLAY DISPLAY XAUTHORITY \
	HYPRLAND_INSTANCE_SIGNATURE HYPRLAND_CMD HL_INITIAL_WORKSPACE_TOKEN \
	XDG_SESSION_ID XDG_SESSION_TYPE XDG_SESSION_CLASS XDG_SESSION_DESKTOP \
	XDG_CURRENT_DESKTOP DESKTOP_SESSION XDG_SEAT XDG_VTNR; do
	args+=(--unsetenv "${unset_var}")
done

printf '[freebuff-box] Sandboxed to: %s\n' "${project_dir}" >&2
for share in "${shares[@]}"; do
	printf '[freebuff-box] also read-write: %s\n' "${share}" >&2
done

# Started before exec so the watcher snapshots the logs before Freebuff writes
# anything, and detached from the terminal. It runs on the host (notify-send
# needs the session bus) and exits when bwrap does.
freebuff_notify_watch "$$" "${freebuff_state}" "${project_name}" "${freebuff_hostname}" </dev/null >/dev/null 2>&1 &

# The fd has to survive exec: bwrap reads the BPF program from it and installs
# the filter in the child, after the mounts are in place.
exec 9<"${seccomp_filter}"
exec bwrap "${args[@]}" --seccomp 9 -- "${freebuff_bin}" "$@"
