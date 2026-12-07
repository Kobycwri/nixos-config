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
