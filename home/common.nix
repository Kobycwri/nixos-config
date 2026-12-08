# Shared home-manager configuration (all users/hosts)
{
  pkgs,
  inputs,
  ...
}: {
  home = {
    # Enable programs and services defined in home-manager modules.
    stateVersion = "26.05";

    # Follow nixpkgs-unstable without home-manager warning that it is newer
    # than the release home-manager was written for.
    enableNixpkgsReleaseCheck = false;

    # Ensure important programs are provided by home-manager rather than the
    # system configuration, so the two cannot drift apart.
    packages = [
      (inputs.yapfast.packages.${pkgs.stdenv.hostPlatform.system}.default.overrideAttrs (oldAttrs: {
        # Build yapfast against its bundled AWS-LC instead of the system one.
        dontCargoUseSystemLibs = true;

        # aws-lc-sys compiles that bundled C library with cmake.
        nativeBuildInputs =
          (oldAttrs.nativeBuildInputs or [])
          ++ [
            pkgs.cmake
          ];
      }))
    ];
  };
}
