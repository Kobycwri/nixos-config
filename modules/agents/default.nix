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

  programs.nix-index.enable = true;

  # Command-not-found suggestions come from nix-index here: the bash/zsh/fish
  # hooks are on by default and search the prebuilt nix-index-database.
  # nixpkgs' own programs.command-not-found is mutually exclusive with them
  # and cannot work anyway, since it needs a programs.sqlite that only channel
  # tarballs ship and a flake input does not have.
}
