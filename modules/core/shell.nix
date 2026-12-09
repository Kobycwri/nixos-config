# Interactive shell: nushell for `main` (assigned in users.nix), a minimal dash
# as /bin/sh, and a starship prompt. Every script under home/scripts runs under
# sh, which is why /bin/sh has to stay a POSIX shell.
{pkgs, ...}: {
  programs.nushell.enable = true;

  # Minimal /bin/sh; dash is far smaller than bash.
  environment.binsh = "${pkgs.dash}/bin/dash";

  programs.starship = {
    enable = true;
    settings = {
      add_newline = false;
      nix_shell = {
        symbol = "❄️ ";
        format = "via [$symbol\\($name\\)]($style) ";
      };
    };
  };
}
