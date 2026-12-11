# Interactive shell: nushell for `main` (assigned in users.nix) and a minimal
# dash as /bin/sh. Every script under home/scripts runs under sh, which is why
# /bin/sh has to stay a POSIX shell.
{pkgs, ...}: {
  programs.nushell.enable = true;

  # users.nix points `main` at nushell; /etc/shells is built from
  # environment.shells, so without this polkit and chsh both report the login
  # shell as invalid (and polkit is what run0 asks).
  environment.shells = [pkgs.nushell];

  # Root has no nushell config of its own, and run0 starts $SHELL — nushell — as
  # root, so a config-less `nu` prints its welcome banner on every elevation.
  # The module installs this as a vendor autoload in the system profile, which
  # every user's nu reads after its config.nu; home/programs/nushell.nix sets
  # the same value for `main`, and a user autoload can still turn it back on.
  programs.nushell.interactiveShellInit = ''
    $env.config.show_banner = false
  '';

  # Minimal /bin/sh; dash is far smaller than bash.
  environment.binsh = "${pkgs.dash}/bin/dash";
}
