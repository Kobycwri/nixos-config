# Interactive shell: nushell for the host user and a minimal dash as /bin/sh.
# The user's nushell settings are in the home-manager block below.
# Background: docs/core.md
{
  config,
  pkgs,
  ...
}: {
  programs.nushell.enable = true;

  # /etc/shells is built from environment.shells; without this, polkit and
  # chsh report the user's login shell as invalid.
  environment.shells = [pkgs.nushell];

  # run0 starts $SHELL (nushell) as root, which has no user config. Hide the
  # welcome banner on every elevation.
  programs.nushell.interactiveShellInit = ''
    $env.config.show_banner = false
  '';

  # Minimal /bin/sh; dash is far smaller than bash.
  environment.binsh = "${pkgs.dash}/bin/dash";

  home-manager.users.${config.primaryUser} = {
    programs = {
      nushell = {
        enable = true;
        # nushell comes from the system; this only writes its config.
        package = null;
        # Read home.sessionVariables and the system session environment, so a
        # login shell outside Hyprland works. This is the 26.11 default.
        loadSessionVariables = true;

        extraConfig = ''
          # Hide the launch banner; print only the startup time.
          $env.config.show_banner = false

          # Tab completion matches anywhere in the name, not only the prefix.
          $env.config.completions.algorithm = "fuzzy"

          if $nu.is-interactive {
            print $'Startup Time: ($nu.startup-time)'
          }

          # CMD_DURATION_MS is milliseconds. Short runs stay in ms; longer
          # runs show hours, minutes and seconds.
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

          # Right prompt: last exit code, command duration, clock.
          # CMD_DURATION_MS is the sentinel "0823" until the first command.
          $env.PROMPT_COMMAND_RIGHT = {||
            let duration = if $env.CMD_DURATION_MS == "0823" { "" } else { format-duration ($env.CMD_DURATION_MS | into int) }
            let exit_code = if $env.LAST_EXIT_CODE != 0 { $"(ansi red_bold)($env.LAST_EXIT_CODE)(ansi reset)" } else { "" }
            let clock = (date now | format date "%H:%M")
            [$exit_code $duration $clock] | where {|part| $part != "" } | str join " "
          }

          # Launch the sandboxed freebuff with the music directories shared,
          # so retagging works without typing FREEBUFF_BOX_SHARE.
          def freebuff-music [] {
            FREEBUFF_BOX_SHARE=$"($env.HOME)/Music ($env.HOME)/.local/share/beets ($env.HOME)/.config/beets" freebuff
          }

          # 7zz needs -o joined to the path; this adds path completion,
          # ~ expansion and folder creation.
          def unzip [archive: path, dest?: path] {
            let archive = ($archive | path expand)
            let out = if $dest == null { $env.PWD } else { $dest | path expand }
            ^7zz x $archive $"-o($out)"
          }
        '';
      };

      # Shell integrations for the user profile.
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
  };
}
