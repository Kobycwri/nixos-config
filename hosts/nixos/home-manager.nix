# Enable per-user home-manager on this host.
#
# `users.main` receives the exact same module as the flake's
# homeConfigurations."main@nixos" entry (home/nixos.nix), so the
# system-managed activation and a standalone `nix build .#homeConfigurations
# ...` always produce identical results.
{
  inputs,
  localBuild,
  ...
}: {
  home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    extraSpecialArgs = {inherit inputs localBuild;};

    users.main = import ../../home/nixos.nix;
  };
}
