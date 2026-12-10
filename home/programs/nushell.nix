# Nushell settings. modules/core/shell.nix only enables the NixOS module and
# puts nushell in /etc/shells; the interactive configuration belongs to this
# user. The unmanaged ~/.config/nushell/{config,env}.nu never held anything but
# the comment block nushell writes on first launch, so home-manager owns them
# from now on and everything not set here keeps nushell's built-in default.
_: {
  programs.nushell = {
    enable = true;

    # home.stateVersion is 26.05, so the module would otherwise stay on the
    # legacy default (false) and warn on every build. Adopting the 26.11
    # default makes env.nu pick up home.sessionVariables and the system
    # session environment, which a login shell started outside Hyprland needs.
    loadSessionVariables = true;

    extraConfig = ''
      # The launch banner (logo, version, links, "time since first commit")
      # is noise on every new terminal; keep only its timing line and print it
      # ourselves. Interactive-only so `nu -c` scripts stay quiet.
      $env.config.show_banner = false

      if $nu.is-interactive {
        print $'Startup Time: ($nu.startup-time)'
      }

      # The sandboxed front end, so a bare `freebuff` never sees the host home
      # directory or the ability to sudo. The raw binary stays reachable by
      # full path (/run/current-system/sw/bin/freebuff) when the sandbox gets
      # in the way.
      alias freebuff = freebuff-box
    '';
  };
}
