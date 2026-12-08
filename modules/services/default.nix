# Background system services: store garbage collection and the keyring that
# applications use for secret storage.
{...}: {
  imports = [
    ./keyrings.nix
    ./gc.nix
  ];
}
