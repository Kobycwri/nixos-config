# Nushell settings. modules/core/shell.nix only enables the NixOS module and
# puts nushell in /etc/shells; the interactive configuration belongs to this
# user. The unmanaged ~/.config/nushell/{config,env}.nu never held anything but
# the comment block nushell writes on first launch, so home-manager owns them
# from now on and everything not set here keeps nushell's built-in default.
_: {
  programs = {
    nushell = {
      enable = true;
      # nushell itself comes from the system (modules/core/shell.nix); this only
      # writes its config, so no second copy is installed in the profile.
      package = null;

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

        # Tab completion matches anywhere in the name, not only the prefix.
        $env.config.completions.algorithm = "fuzzy"

        if $nu.is-interactive {
          print $'Startup Time: ($nu.startup-time)'
        }

        # CMD_DURATION_MS is a plain number of milliseconds. Short runs stay in
        # ms; longer ones show hours, minutes and seconds so they read at a glance.
        def format-duration [ms: int] {
          if $ms < 1000 {
            $"($ms)ms"
          } else {
            let total_s = ($ms / 1000 | math floor)
            let h = ($total_s / 3600 | math floor)
            let m = (($total_s mod 3600) / 60 | math floor)
            let s = ($total_s mod 60)
            let parts = [
              (if $h > 0 { $"($h)h" } else { "" })
              (if $m > 0 { $"($m)m" } else { "" })
              (if $s > 0 { $"($s)s" } else { "" })
            ] | where {|part| $part != "" }
            if ($parts | is-empty) { "0s" } else { $parts | str join " " }
          }
        }

        # The right prompt keeps the clock and the last exit code and adds how
        # long the last command took. CMD_DURATION_MS is the sentinel "0823"
        # before the first command runs, so the first prompt shows no duration.
        $env.PROMPT_COMMAND_RIGHT = {||
          let duration = if $env.CMD_DURATION_MS == "0823" { "" } else { format-duration ($env.CMD_DURATION_MS | into int) }
          let exit_code = if $env.LAST_EXIT_CODE != 0 { $"(ansi red_bold)($env.LAST_EXIT_CODE)(ansi reset)" } else { "" }
          let clock = (date now | format date "%H:%M")
          [$exit_code $duration $clock] | where {|part| $part != "" } | str join " "
        }

        # `freebuff` is the sandboxed front end system-wide (modules/agents), so
        # a bare `freebuff` never sees the host home directory or the ability to
        # sudo. `freebuff-raw` is the unsandboxed binary when the box gets in the
        # way; nushell needs no alias for either.

        # Opt the music library, beets database and beets config into one
        # sandbox launch, so retagging works without typing FREEBUFF_BOX_SHARE.
        def freebuff-music [] {
          FREEBUFF_BOX_SHARE=$"($env.HOME)/Music ($env.HOME)/.local/share/beets ($env.HOME)/.config/beets" freebuff
        }

        # 7zz has no shell completion and needs -o joined to the path; typed
        # path arguments get tab completion, ~ expansion and folder creation.
        def unzip [archive: path, dest?: path] {
          let archive = ($archive | path expand)
          let out = if $dest == null { $env.PWD } else { $dest | path expand }
          ^7zz x $archive $"-o($out)"
        }
      '';
    };

    # Shell integrations for the user profile. direnv loads a project's flake
    # devShell from its .envrc (nix-direnv is on by default); zoxide adds the
    # `z` jump; fzf provides fuzzy history and file search.
    direnv = {
      enable = true;
      enableNushellIntegration = true;
    };

    zoxide = {
      enable = true;
      enableNushellIntegration = true;
    };

    fzf = {
      enable = true;
      enableNushellIntegration = true;
    };
  };
}
