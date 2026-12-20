# Shared home-manager configuration (all users/hosts)
{
  pkgs,
  inputs,
  localBuild,
  ...
}: let
  # yapfast gives no desktop notification while its window is focused, so a
  # message in another conversation only makes a sound. The patch shows the
  # notification unless that conversation is the one being read, as the sound
  # already does.
  yapfast = localBuild pkgs (inputs.yapfast.packages.${pkgs.stdenv.hostPlatform.system}.default.overrideAttrs (old: {
    patches = (old.patches or []) ++ [./yapfast-notifications.patch];
  }));
in {
  # Write ~/.config/user-dirs.dirs with the standard XDG folders and create
  # any that are missing. Existing directories stay as they are. Every folder
  # uses the home-manager default path: Desktop, Documents, Downloads, Music,
  # Pictures, Projects, Public, Templates and Videos.
  xdg.userDirs = {
    enable = true;
    createDirectories = true;
  };
  # The file may already exist from before these folders were managed.
  # Replace it instead of stopping activation with "would be clobbered".
  xdg.configFile."user-dirs.dirs".force = true;

  home = {
    # Enable programs and services defined in home-manager modules.
    stateVersion = "26.05";

    # Move an existing real file to <name>.backup before linking a managed file
    # in its place, instead of aborting activation. Apps such as Noctalia rewrite
    # their config, so a switch can hit a collision.
    backupFileExtension = "backup";

    # Flake packages with no NixOS module to install them go here, so only
    # this user gets them and they follow the flake input's pin.
    packages = [
      # yapfast has no binary cache and compiles here; opt it in to mold and a
      # 32 KiB tcache during the build without changing nixpkgs' stdenv. Upstream
      # already builds against its bundled AWS-LC with cmake.
      yapfast
    ];
  };
}
