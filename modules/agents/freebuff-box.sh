#!/usr/bin/env bash
# freebuff-box: run freebuff inside a bubblewrap sandbox.
#
# The agent, and every shell command it starts, sees an empty /home, no
# removable or network mounts, no user session (/run/user) and no root files.
# /nix stays readable so `nix develop`, direnv and the store keep working, and
# the directory the wrapper was started in is the only host path writable
# besides the sandbox home.
#
# The sandbox home lives at ~/.local/share/freebuff-sandbox-home and is bound
# *over* $HOME. bwrap resolves bind sources against the host root, not the new
# tree, so that source still works after /home has been replaced by a tmpfs.
#
# What this does not protect: the project directory itself. Anything the agent
# leaves behind (a git hook, a Makefile) runs unsandboxed the next time you use
# it from the host, and the nix daemon socket is still reachable so that
# `nix develop` works. Both are deliberate; see README.md.

readonly host_home="${HOME:?HOME must be set}"
readonly project_dir="${PWD}"
readonly freebuff_bin="@freebuff@"
readonly sandbox_home="${XDG_DATA_HOME:-${host_home}/.local/share}/freebuff-sandbox-home"

if [ "${project_dir}" = "/" ] || [ "${project_dir}" = "${host_home}" ]; then
	printf '[freebuff-box] refusing to run in %s\n' "${project_dir}" >&2
	printf '[freebuff-box] start it inside the project you want to expose\n' >&2
	exit 2
fi

# The sandbox home is the only state that survives a run, so it also carries
# the login token and the git identity. Nothing else is copied from the host.
mkdir -p "${sandbox_home}/.config/manicode" "${sandbox_home}/.xdg-runtime"
chmod 700 "${sandbox_home}/.xdg-runtime"

credentials="${host_home}/.config/manicode/credentials.json"
if [ -f "${credentials}" ] && [ ! -e "${sandbox_home}/.config/manicode/credentials.json" ]; then
	install -m 600 "${credentials}" "${sandbox_home}/.config/manicode/credentials.json"
fi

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

args=(
	--die-with-parent
	--new-session
	--unshare-all
	--share-net
	--cap-drop ALL
	--ro-bind / /
	--dev /dev
	--proc /proc
)

# Everything below hides host data. Each path is checked first, because a tmpfs
# on a missing mountpoint aborts bwrap and these do not all exist on every
# machine. /run is deliberately not masked as a whole: /run/nscd and
# /etc/resolv.conf are what make DNS lookups work.
home_parent="$(dirname -- "${host_home}")"
readonly home_parent
if [ "${home_parent}" != "/" ]; then
	args+=(--tmpfs "${home_parent}")
fi
for masked in /tmp /var/tmp /mnt /media /run/media /root /srv /run/user; do
	if [ -d "${masked}" ]; then
		args+=(--tmpfs "${masked}")
	fi
done

args+=(
	--bind "${sandbox_home}" "${host_home}"
	--bind "${project_dir}" "${project_dir}"
	--chdir "${project_dir}"
	--setenv HOME "${host_home}"
	--setenv TMPDIR /tmp
	--setenv XDG_RUNTIME_DIR "${sandbox_home}/.xdg-runtime"
	--unsetenv SSH_AUTH_SOCK
	--unsetenv GPG_AGENT_INFO
	--unsetenv DBUS_SESSION_BUS_ADDRESS
)

printf '[freebuff-box] Sandboxed to: %s\n' "${project_dir}" >&2

exec bwrap "${args[@]}" -- "${freebuff_bin}" "$@"
