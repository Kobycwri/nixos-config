# Base home-manager profile for the host's primary user: shared user settings
# and the terminal polkit agent wrapper. Feature modules add their own
# home-manager.users.${primaryUser} blocks. Background: docs/user.md
{config, ...}: {
  home-manager.users.${config.primaryUser} = {pkgs, ...}: {
    # Standard XDG folders; create missing ones and keep existing ones.
    xdg.userDirs = {
      enable = true;
      createDirectories = true;
    };
    # Replace a pre-existing file instead of failing activation.
    xdg.configFile."user-dirs.dirs".force = true;

    home = {
      stateVersion = "26.05";

      # Back up real files before linking; apps like Noctalia rewrite their config.
      backupFileExtension = "backup";

      packages = [
        # Drop --fallback so systemd tools prompt in the terminal; details:
        # docs/core.md.
        (pkgs.writeShellScriptBin "pkttyagent" ''
          args=()
          for arg in "$@"; do
            [ "$arg" = "--fallback" ] || args+=("$arg")
          done
          exec ${pkgs.polkit.bin}/bin/pkttyagent "''${args[@]}"
        '')
      ];
    };
  };
}
