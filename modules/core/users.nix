# The interactive account: name comes from `primaryUser` (set by the host's
# user.nix); home-manager feature blocks attach to the same name.
# Background: docs/core.md
{
  config,
  lib,
  pkgs,
  ...
}: {
  options.primaryUser = lib.mkOption {
    type = lib.types.str;
    description = "Login name of the host's primary user.";
  };

  config = {
    # Passwords come from `passwd` at runtime; mutableUsers stays true.

    users.users.${config.primaryUser} = {
      isNormalUser = true;
      description = config.primaryUser;
      # gamemode: let GameMode helpers through polkit (needs a new login).
      extraGroups = ["wheel" "gamemode"];
      shell = pkgs.nushell;
    };

    # run0 (systemd/polkit elevation) with a `sudo` shim; real sudo is disabled.
    # Terminal prompts stay in the terminal through the pkttyagent wrapper.
    security = {
      run0 = {
        enable = true;
        sudo-shim.enable = true;

        # Cache one approval for the active session; password still needed once.
        persistentAuth.enable = true;
      };

      # Keep terminal pkexec prompts in the terminal; GUI-launched pkexec keeps
      # the GUI prompt (no pty).
      polkit.package = pkgs.polkit.overrideAttrs (old: {
        patches = (old.patches or []) ++ [./polkit-pkexec-terminal.patch];
      });

      # sudo is replaced by the shim; polkit is the only path to root.
      sudo.enable = false;
    };
  };
}
