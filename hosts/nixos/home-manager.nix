# Enable home-manager for the host user. Feature modules attach their user
# settings to home-manager.users.<primaryUser>; the base profile is
# modules/core/home.nix. Background: docs/host.md
{
  inputs,
  localBuild,
  ...
}: {
  home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    extraSpecialArgs = {inherit inputs localBuild;};
  };
}
