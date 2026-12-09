# Interactive shell: nushell for `main` (assigned in users.nix) and a minimal
# dash as /bin/sh. Every script under home/scripts runs under sh, which is why
# /bin/sh has to stay a POSIX shell.
{pkgs, ...}: {
  programs.nushell.enable = true;

  # users.nix points `main` at nushell; /etc/shells is built from
  # environment.shells, so without this polkit, sudo and chsh all report the
  # login shell as invalid.
  environment.shells = [pkgs.nushell];

  # Minimal /bin/sh; dash is far smaller than bash.
  environment.binsh = "${pkgs.dash}/bin/dash";
}
