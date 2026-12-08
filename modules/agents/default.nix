# Coding-agent tooling: freebuff comes from the llm-agents flake input, and
# nix-index-database supplies a prebuilt index so `nix-locate` and
# command-not-found answer without building the index on this machine.
{
  pkgs,
  inputs,
  ...
}: {
  imports = [
    inputs.nix-index-database.nixosModules.nix-index
  ];

  environment.systemPackages = [
    # Pull directly from the flake input
    inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.freebuff
    pkgs.alejandra
    pkgs.nix-output-monitor
  ];

  # nix-index-database's module enables programs.nix-index itself, with the
  # prebuilt database, and turns off command-not-found. nixpkgs' own
  # programs.command-not-found is mutually exclusive with those hooks and
  # cannot work anyway, since it needs a programs.sqlite that only channel
  # tarballs ship and a flake input does not have.
}
