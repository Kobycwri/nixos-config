{ pkgs, inputs, ... }:

{
  environment.systemPackages = [
      # Pull directly from the flake input
      inputs.llm-agents.packages.${pkgs.system}.freebuff
    ];
}
