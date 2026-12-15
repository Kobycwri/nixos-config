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

      # The right prompt keeps the clock and the last exit code and adds how
      # long the last command took. CMD_DURATION_MS is the sentinel "0823"
      # before the first command runs, so the first prompt shows no duration.
      $env.PROMPT_COMMAND_RIGHT = {||
        let duration = if $env.CMD_DURATION_MS == "0823" { "" } else { $"($env.CMD_DURATION_MS)ms" }
        let exit_code = if $env.LAST_EXIT_CODE != 0 { $"(ansi red_bold)($env.LAST_EXIT_CODE)(ansi reset)" } else { "" }
        let clock = (date now | format date "%H:%M")
        [$exit_code $duration $clock] | where {|part| $part != "" } | str join " "
      }

      # `freebuff` is the sandboxed front end system-wide (modules/agents), so
      # a bare `freebuff` never sees the host home directory or the ability to
      # sudo. `freebuff-raw` is the unsandboxed binary when the box gets in the
      # way; nushell needs no alias for either.
    '';
  };
}
