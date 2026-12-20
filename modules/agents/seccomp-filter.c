/* Builds the BPF filter that freebuff-box hands to `bwrap --seccomp`.
 *
 * Default action is ALLOW: the sandbox is a general-purpose development
 * environment, so an allowlist would break toolchains (JVM, Go, Rust, Node all
 * need clone/ioctl/mmap variants that no curated list keeps up with). What gets
 * denied is the set of calls that only ever serve privilege escalation, kernel
 * introspection or namespace tricks - none of which a coding agent needs, and
 * several of which are the usual first step out of a namespace sandbox.
 *
 * The filter is installed by bwrap in the sandboxed child just before it execs
 * the command, so bwrap's own mount/unshare work is unaffected.
 *
 * On x86_64 libseccomp also wraps the rules in an architecture guard: a call
 * arriving through the i386 compat entry (int $0x80) or carrying the x32
 * syscall bit is killed before the deny-list is consulted, so neither ABI can
 * slip past it. Do not "fix" that by adding SCMP_ARCH_X86 or SCMP_ARCH_X32 -
 * it would let 32-bit binaries into the sandbox instead of rejecting them.
 */
#include <errno.h>
#include <fcntl.h>
#include <seccomp.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

static const char *const denied[] = {
    /* joining or re-entering namespaces, and mounting into them */
    "setns",
    "mount",
    "umount2",
    "pivot_root",
    "chroot",
    /* the new mount API: denying mount alone would leave these to create and
     * move mounts inside a user namespace */
    "fsopen",
    "fsconfig",
    "fsmount",
    "fspick",
    "open_tree",
    "move_mount",
    "mount_setattr",
    /* cross-process memory and debugging */
    "ptrace",
    "process_vm_readv",
    "process_vm_writev",
    /* kernel interfaces with a long history of privilege-escalation bugs */
    "bpf",
    "perf_event_open",
    "userfaultfd",
    "io_uring_setup",
    "io_uring_enter",
    "io_uring_register",
    "keyctl",
    "add_key",
    "request_key",
    "open_by_handle_at",
    "name_to_handle_at",
    /* kernel and boot state */
    "kexec_load",
    "kexec_file_load",
    "init_module",
    "finit_module",
    "delete_module",
    "reboot",
    "swapon",
    "swapoff",
    "acct",
    "syslog",
    "sethostname",
    "setdomainname",
    "settimeofday",
    "clock_settime",
    "clock_adjtime",
    "adjtimex",
};

int main(int argc, char **argv) {
	if (argc != 2) {
		fprintf(stderr, "usage: %s <out.bpf>\n", argv[0]);
		return 2;
	}

	scmp_filter_ctx ctx = seccomp_init(SCMP_ACT_ALLOW);
	if (ctx == NULL) {
		perror("seccomp_init");
		return 1;
	}

	for (size_t i = 0; i < sizeof(denied) / sizeof(denied[0]); i++) {
		int nr = seccomp_syscall_resolve_name(denied[i]);
		/* Absent on this architecture (or a different kernel version): skip
		 * rather than fail the build, the filter is defence in depth. */
		if (nr == __NR_SCMP_ERROR) {
			fprintf(stderr, "%s: not available on this arch, skipped\n", denied[i]);
			continue;
		}
		int rc = seccomp_rule_add(ctx, SCMP_ACT_ERRNO(EPERM), nr, 0);
		if (rc < 0) {
			fprintf(stderr, "%s: %s\n", denied[i], strerror(-rc));
			seccomp_release(ctx);
			return 1;
		}
	}

	/* The wrapper omits bwrap --new-session so the sandbox keeps the
	 * controlling terminal and receives SIGWINCH on resize. Deny the
	 * terminal-injection ioctl that --new-session guards against instead
	 * (CVE-2017-5226). */
	int rc = seccomp_rule_add(
		ctx,
		SCMP_ACT_ERRNO(EPERM),
		SCMP_SYS(ioctl),
		1,
		SCMP_A1(SCMP_CMP_EQ, TIOCSTI));
	if (rc < 0) {
		fprintf(stderr, "ioctl(TIOCSTI): %s\n", strerror(-rc));
		seccomp_release(ctx);
		return 1;
	}

	int fd = open(argv[1], O_WRONLY | O_CREAT | O_TRUNC, 0600);
	if (fd < 0) {
		perror(argv[1]);
		seccomp_release(ctx);
		return 1;
	}
	rc = seccomp_export_bpf(ctx, fd);
	if (rc < 0) {
		fprintf(stderr, "seccomp_export_bpf: %s\n", strerror(-rc));
	}
	close(fd);
	seccomp_release(ctx);
	return rc < 0 ? 1 : 0;
}
