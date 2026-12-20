# The one interactive account. Home-manager attaches to it from
# hosts/nixos/home-manager.nix; anything user-specific belongs under home/.
{pkgs, ...}: {
  # Passwords are managed with passwd at runtime, not from hashedPassword in
  # this repo; users.mutableUsers stays at its default (true), so a rebuild
  # does not reset them.

  users.users.main = {
    isNormalUser = true;
    description = "main";
    # `gamemode` lets the GameMode helpers (CPU governor, split-lock toggle)
    # run through polkit without a password prompt. A new login is needed for
    # the group to reach the running session.
    extraGroups = ["wheel" "gamemode"];
    shell = pkgs.nushell;
  };

  # run0 is systemd's elevation tool: no setuid binary, no sudoers parser, PID 1
  # asks polkit and forks a fresh service. sudo is disabled below and replaced
  # by the shim, which installs a `sudo` that just execs run0, so a script or a
  # habit that types sudo still works. The module asserts the two go together:
  # the shim cannot be enabled while real sudo or sudo-rs is.
  #
  # From a terminal, run0 (and the other systemd tools: systemctl, loginctl,
  # ...) starts pkttyagent --fallback, which loses to the session's GUI agent
  # and opens a window. The pkttyagent wrapper in home/programs/default.nix
  # drops --fallback, so the prompt stays on the terminal instead.
  security = {
    run0 = {
      enable = true;
      sudo-shim.enable = true;

      # Without this every run0 prompts again. The generated rule returns
      # AUTH_ADMIN_KEEP for the local active session on
      # org.freedesktop.systemd1.manage-units, which caches one approval for
      # security.polkit.settings.Polkitd.ExpirationSeconds. The password is still
      # required the first time: wheelNeedsPassword stays at its default of true.
      persistentAuth.enable = true;
    };

    # pkexec normally picks the session's GUI agent (hyprpolkitagent) even when
    # run from a terminal. The patch registers pkexec's own text agent for the
    # calling process before its first check when the controlling terminal is a
    # pseudo-terminal, so terminal pkexec prompts in the terminal. A pkexec
    # launched by a GUI app has no pty and keeps the GUI prompt.
    polkit.package = pkgs.polkit.overrideAttrs (old: {
      patches = (old.patches or []) ++ [./polkit-pkexec-terminal.patch];
    });

    # Removed with the shim, not left in as a second path to root: with real sudo
    # gone, polkit is the only thing that grants elevation, and that is where the
    # persistent rule above already lives.
    sudo.enable = false;
  };
}
