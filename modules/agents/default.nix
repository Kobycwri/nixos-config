{
  pkgs,
  inputs,
  ...
}: {
  environment.systemPackages = [
    # Pull directly from the flake input
    inputs.llm-agents.packages.${pkgs.system}.freebuff
    pkgs.alejandra
    pkgs.nix-output-monitor
    pkgs.nix-index
  ];

  programs.nix-index.enable = true;
}
