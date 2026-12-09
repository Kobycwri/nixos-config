# Shared home-manager configuration (all users/hosts)
{
  pkgs,
  inputs,
  ...
}: {
  home = {
    # Enable programs and services defined in home-manager modules.
    stateVersion = "26.05";

    # Flake packages with no NixOS module to install them go here, so only
    # this user gets them and they follow the flake input's pin.
    packages = [
      # Upstream already builds against its bundled AWS-LC with cmake.
      inputs.yapfast.packages.${pkgs.stdenv.hostPlatform.system}.default
    ];
  };
}
