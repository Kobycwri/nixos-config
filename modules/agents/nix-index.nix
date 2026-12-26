# nix-index with the prebuilt database from the nix-index-database input.
# Background: docs/agents.md
{inputs, ...}: {
  imports = [
    inputs.nix-index-database.nixosModules.nix-index
  ];

  # nix-index-database enables nix-index with a prebuilt database;
  # command-not-found cannot work from a flake pin.
}
