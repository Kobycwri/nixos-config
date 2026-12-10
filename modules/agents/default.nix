# Coding-agent tooling: freebuff comes from the llm-agents flake input, and
# nix-index-database supplies a prebuilt index so `nix-locate` and
# command-not-found answer without building the index on this machine.
{
  pkgs,
  inputs,
  ...
}: let
  freebuff = inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.freebuff;

  # The sandboxed front end. The binary is interpolated rather than looked up
  # on PATH, so the wrapper works in any shell. What it keeps and what it
  # hides is documented in freebuff-box.sh itself.
  freebuff-box = pkgs.writeShellApplication {
    name = "freebuff-box";
    runtimeInputs = [pkgs.bubblewrap pkgs.coreutils pkgs.git];
    text =
      builtins.replaceStrings
      ["@freebuff@"]
      ["${freebuff}/bin/freebuff"]
      (builtins.readFile ./freebuff-box.sh);
  };
in {
  imports = [
    inputs.nix-index-database.nixosModules.nix-index
  ];

  environment.systemPackages = [
    # Pull directly from the flake input
    freebuff
    freebuff-box
    pkgs.alejandra
    pkgs.nix-output-monitor
  ];

  # nix-index-database's module enables programs.nix-index itself, with the
  # prebuilt database, and turns off command-not-found. nixpkgs' own
  # programs.command-not-found is mutually exclusive with those hooks and
  # cannot work anyway, since it needs a programs.sqlite that only channel
  # tarballs ship and a flake input does not have.
}
