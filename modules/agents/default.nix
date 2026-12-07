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
}
