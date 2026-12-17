# Shared home-manager configuration (all users/hosts)
{
  pkgs,
  inputs,
  ...
}: let
  # yapfast has no binary cache and compiles here; opt it in to mold and a
  # 32 KiB tcache during the build without changing nixpkgs' stdenv.
  localBuild = drv:
    drv.overrideAttrs (old: {
      env =
        (old.env or {})
        // {
          NIX_CFLAGS_LINK = "-fuse-ld=mold";
          GLIBC_TUNABLES = "glibc.malloc.tcache_max=32768";
        };
      nativeBuildInputs = (old.nativeBuildInputs or []) ++ [pkgs.mold];
    });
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
      # Upstream already builds against its bundled AWS-LC with cmake.
      (localBuild inputs.yapfast.packages.${pkgs.stdenv.hostPlatform.system}.default)
    ];
  };
}
