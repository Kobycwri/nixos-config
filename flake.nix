# Background: docs/flake.md
{
  description = "My NixOS configuration";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    # Only chaotic and yapfast keep their own nixpkgs pin; the rest follow.
    chaotic = {
      url = "github:chaotic-cx/nyx/nyxpkgs-unstable";
      inputs.home-manager.follows = "home-manager";
    };
    home-manager = {
      url = "github:nix-community/home-manager";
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
    # Android edition (binary `mocktail`), installed next to the Mac client.
    nightcap-android = {
      url = "github:CoderDayton/nightcap";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    stylix = {
      url = "github:nix-community/stylix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Own nixpkgs pin (source build); temporarily tracks PR #696 for testing.
    yapfast.url = "github:yapfast/yapfast/pull/696/head";
    llm-agents = {
      url = "github:numtide/llm-agents.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nix-index-database = {
      url = "github:nix-community/nix-index-database";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # SLSsteam, loaded into Steam through LD_AUDIT; small local build.
    sls-steam = {
      url = "github:AceSLS/SLSsteam";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Local GTK Roblox launcher (own git repository at ~/Projects/roblox-launcher).
    roblox-launcher = {
      url = "git+file:///home/main/Projects/roblox-launcher?ref=main";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = {
    nixpkgs,
    home-manager,
    ...
  } @ inputs: let
    # One platform source for the flake and the host.
    system = import ./hosts/nixos/platform.nix;

    nixos = nixpkgs.lib.nixosSystem {
      specialArgs = {inherit inputs localBuild;}; # enables flake inputs to modules
      modules = [
        ./hosts/nixos
        home-manager.nixosModules.home-manager
        inputs.stylix.nixosModules.stylix
        inputs.chaotic.nixosModules.default
      ];
    };

    # Tooling uses a plain package set instead of `nixos.pkgs`, so a module
    # error cannot break `nix fmt` or `nix develop`.
    toolSystems = [system];
    forToolSystems = f: nixpkgs.lib.genAttrs toolSystems (s: f nixpkgs.legacyPackages.${s});

    pkgs = nixpkgs.legacyPackages.${system};

    # mold + 32 KiB tcache for locally built packages (docs/flake.md).
    localBuild = pkgs: drv:
      drv.overrideAttrs (old: {
        env =
          (old.env or {})
          // {
            NIX_CFLAGS_LINK = "-fuse-ld=mold";
            GLIBC_TUNABLES = "glibc.malloc.tcache_max=32768";
          };
        nativeBuildInputs = (old.nativeBuildInputs or []) ++ [pkgs.mold];
      });
  in {
    nixosConfigurations.nixos = nixos;

    # `nix fmt` formats the tree with the same tool `alejandra .` uses.
    formatter = forToolSystems (p: p.alejandra);

    # Host-keyed: `toplevel` builds only for this machine.
    checks.${system} = {
      # Full system (`--no-build` stops after evaluation).
      toplevel = nixos.config.system.build.toplevel;

      # Fails when a tracked .nix file is not alejandra-formatted.
      formatting = pkgs.runCommandLocal "check-formatting" {nativeBuildInputs = [pkgs.alejandra];} ''
        alejandra --check ${./.}
        touch $out
      '';

      # Fails when a script is not shfmt-formatted.
      # Fix: `nix develop --command shfmt -w .`.
      shellformat = pkgs.runCommandLocal "check-shellformat" {nativeBuildInputs = [pkgs.shfmt];} ''
        cd ${./.}
        find . -name '*.sh' -print0 | xargs -0 --no-run-if-empty shfmt --diff
        # The pre-commit hook cannot be named with an extension (git requires
        # the bare name), so `-name '*.sh'` misses it.
        if [ -f .githooks/pre-commit ]; then shfmt --diff .githooks/pre-commit; fi
        touch $out
      '';

      # deadnix reports unused bindings, statix reports anti-patterns.
      lint = pkgs.runCommandLocal "check-lint" {nativeBuildInputs = [pkgs.deadnix pkgs.statix];} ''
        deadnix --fail ${./.}
        statix check ${./.}
        touch $out
      '';

      # shellcheck every .sh file and the pre-commit hook; -x resolves the
      # scripts' `source=...` directives.
      shellcheck = pkgs.runCommandLocal "check-shellcheck" {nativeBuildInputs = [pkgs.shellcheck];} ''
        cd ${./.}
        find . -name '*.sh' -print0 | xargs -0 --no-run-if-empty shellcheck -x
        # Same reason as the shellformat check: the hook has no .sh suffix.
        if [ -f .githooks/pre-commit ]; then shellcheck -x .githooks/pre-commit; fi
        touch $out
      '';

      # actionlint on the workflow files.
      workflows = pkgs.runCommandLocal "check-workflows" {nativeBuildInputs = [pkgs.actionlint];} ''
        cd ${./.}
        actionlint .github/workflows/*.yml
        touch $out
      '';

      # Hyprland --verify-config on every .lua under modules/; it
      # loads the real `hl` API without starting a compositor.
      # The package comes from the config, so an override is verified too.
      lua = pkgs.runCommandLocal "check-lua" {nativeBuildInputs = [nixos.config.programs.hyprland.package];} ''
        export HOME=$TMPDIR XDG_RUNTIME_DIR=$TMPDIR
        failed=0
        while IFS= read -r -d "" f; do
          Hyprland --verify-config -c "$f" || failed=1
        done < <(find ${./modules} -name '*.lua' -print0)
        [ "$failed" -eq 0 ]
        touch $out
      '';
    };

    # `nix run .#check` runs scripts/check.sh from inside the repo.
    apps = forToolSystems (_: {
      check = {
        type = "app";
        program = "${./scripts/check.sh}";
        meta.description = "Run the repository's checks against the working tree (from inside the repository)";
      };
    });

    # default = local tools; ci = the light shell GitHub Actions uses.
    # nix-index stays out of ci (not served by cache.nixos.org).
    devShells = forToolSystems (p: {
      default = p.mkShell {
        packages = with p; [
          actionlint
          alejandra
          deadnix
          desktop-file-utils
          jq
          nix-index
          nom
          nvd
          shellcheck
          shfmt
          statix
        ];
      };

      ci = p.mkShell {
        packages = with p; [
          alejandra
          bash
          git
        ];
      };
    });
  };
}
