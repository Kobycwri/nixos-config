{
  description = "My NixOS configuration";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    chaotic.url = "github:chaotic-cx/nyx/nyxpkgs-unstable";
    home-manager = {
      url = "github:nix-community/home-manager";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    noctalia = {
      url = "github:noctalia-dev/noctalia";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    quadra = {
      url = "github:QuadraHQ/quadra";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nightcap = {
      url = "github:CoderDayton/nightcap-mac";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    stylix = {
      url = "github:nix-community/stylix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    yapfast = {
      url = "github:yapfast/yapfast";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    llm-agents = {
      url = "github:numtide/llm-agents.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nix-index-database = {
      url = "github:nix-community/nix-index-database";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = {
    nixpkgs,
    home-manager,
    sops-nix,
    noctalia,
    chaotic,
    quadra,
    stylix,
    yapfast,
    llm-agents,
    nix-index-database,
    ...
  } @ inputs: let
    system = nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      specialArgs = {inherit inputs;}; # enables flake inputs to modules
      modules = [
        ./hosts/nixos
        sops-nix.nixosModules.sops
        home-manager.nixosModules.home-manager
        inputs.stylix.nixosModules.stylix
        inputs.chaotic.nixosModules.default
      ];
    };
  in {
    nixosConfigurations.nixos = system;

    # Standalone home-manager output. The system applies the same modules via
    # home-manager.users.main (hosts/nixos/home-manager.nix); this entry only
    # exists so the profile can be built/evaluated on its own.
    homeConfigurations."main@nixos" = home-manager.lib.homeManagerConfiguration {
      # Reuse the system's package set so both paths see identical packages.
      pkgs = system.pkgs;
      extraSpecialArgs = {inherit inputs;};
      modules = [
        ./home/nixos.nix
      ];
    };
  };
}
