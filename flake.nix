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
    ...
  } @ inputs: let
    # No `system` argument: `nixosSystem` takes the platform from the host's own
    # `nixpkgs.hostPlatform` (hosts/nixos/default.nix), so an arm64 machine is
    # another host directory rather than an edit to this file.
    nixos = nixpkgs.lib.nixosSystem {
      specialArgs = {inherit inputs;}; # enables flake inputs to modules
      modules = [
        ./hosts/nixos
        sops-nix.nixosModules.sops
        home-manager.nixosModules.home-manager
        inputs.stylix.nixosModules.stylix
        inputs.chaotic.nixosModules.default
      ];
    };

    # The host's evaluated package set and platform drive the flake's other
    # outputs, so there is nothing to keep in sync by hand.
    inherit (nixos) pkgs;
    system = pkgs.stdenv.hostPlatform.system;
  in {
    nixosConfigurations.nixos = nixos;

    # `nix fmt` formats the tree with the same tool `alejandra .` uses.
    formatter.${system} = pkgs.alejandra;

    checks.${system} = {
      # `nix flake check` builds the full system (use --no-build to stop after
      # evaluation).
      toplevel = nixos.config.system.build.toplevel;

      # Fails when a tracked .nix file is not alejandra-formatted.
      formatting = pkgs.runCommandLocal "check-formatting" {nativeBuildInputs = [pkgs.alejandra];} ''
        cp -r ${./.} src
        chmod -R u+w src
        cd src
        alejandra --check .
        touch $out
      '';

      # deadnix reports unused bindings, statix reports anti-patterns.
      lint = pkgs.runCommandLocal "check-lint" {nativeBuildInputs = [pkgs.deadnix pkgs.statix];} ''
        cp -r ${./.} src
        chmod -R u+w src
        cd src
        deadnix --fail .
        statix check .
        touch $out
      '';

      # shellcheck lints the scripts home-manager installs and check.sh itself.
      # `git ls-files` is unavailable in the store copy, so every .sh file in
      # the tree is linted by path instead.
      shellcheck = pkgs.runCommandLocal "check-shellcheck" {nativeBuildInputs = [pkgs.shellcheck];} ''
        cp -r ${./.} src
        chmod -R u+w src
        cd src
        find . -name '*.sh' -print0 | xargs -0 --no-run-if-empty shellcheck
        touch $out
      '';

      # Hyprland reads hyprland.lua through `builtins.readFile`, which Nix sees
      # as an opaque string, so a syntax error in it would otherwise only
      # surface at login.
      lua = pkgs.runCommandLocal "check-lua" {nativeBuildInputs = [pkgs.lua5_4];} ''
        luac -p ${./home/programs/extra/hyprland.lua}
        touch $out
      '';
    };

    # `nix run .#check` runs the repository's own checks against the working
    # tree (a store copy could not see or dry-build uncommitted changes).
    apps.${system}.check = {
      type = "app";
      program = "${./scripts/check.sh}";
    };

    # `nix develop` provides the tools the checks use, plus jq and
    # desktop-file-utils for inspecting what the configuration generates, and
    # nvd for diffing two store closures after a rebuild.
    devShells.${system}.default = pkgs.mkShell {
      packages = with pkgs; [
        alejandra
        deadnix
        desktop-file-utils
        jq
        lua5_4
        nix-index
        nom
        nvd
        shellcheck
        statix
      ];
    };

    # Standalone home-manager output. The system applies the same modules via
    # home-manager.users.main (hosts/nixos/home-manager.nix); this entry only
    # exists so the profile can be built/evaluated on its own.
    homeConfigurations."main@nixos" = home-manager.lib.homeManagerConfiguration {
      # Reuse the system's package set so both paths see identical packages.
      inherit (nixos) pkgs;
      extraSpecialArgs = {inherit inputs;};
      modules = [
        ./home/nixos.nix
      ];
    };
  };
}
