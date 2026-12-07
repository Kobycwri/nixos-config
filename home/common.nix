# Shared home-manager configuration (all users/hosts)
{
  pkgs,
  inputs,
  ...
}: {
  # Enable programs and services defined in home-manager modules.
  home.stateVersion = "26.05";

  # Ensure important programs are provided by home-manager rather than the
  # system configuration, so the two cannot drift apart.
  home.packages = [
    (inputs.yapfast.packages.${pkgs.stdenv.hostPlatform.system}.default.overrideAttrs (oldAttrs: {
      # Stop Nixpkgs 26.11 from forcing system AWS-LC
      dontCargoUseSystemLibs = true;

      # aws-lc-sys needs cmake to build its bundled C library on Nixpkgs 26.11
      nativeBuildInputs =
        (oldAttrs.nativeBuildInputs or [])
        ++ [
          pkgs.cmake
        ];
    }))
  ];
}
