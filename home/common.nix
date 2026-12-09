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

    # Flake packages (which have no NixOS module to install them) go here
    # rather than in environment.systemPackages, so only this user pays for
    # them and they follow the flake input's pin.
    packages = [
      # Upstream already builds against its bundled AWS-LC with cmake.
      inputs.yapfast.packages.${pkgs.stdenv.hostPlatform.system}.default
    ];
  };
}
