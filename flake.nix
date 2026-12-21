{
  description = "My NixOS configuration";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    # An input only keeps its own nixpkgs pin when that pin pays for itself.
    # chaotic's cache (nyx-cache.chaotic.cx) is built against chaotic's own
    # nixpkgs, so following the root one would turn the CachyOS kernel and
    # Proton into local compiles. yapfast has no cache and builds a large Rust
    # tree (LLVM, x264), so its pin keeps a nixpkgs-only bump from rebuilding
    # it. Everything else follows: nightcap ships the release AppImage,
    # nightcap-android is a small source build that is cheap to rebuild, and
    # Quadra compiles locally either way, so a separate pin would only add a
    # source tree and let a named update move their nixpkgs along with them.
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
    # The Android edition, installed next to the Mac one. Different binary
    # (`mocktail`) and app id (io.github.CoderDayton.nightcap), so nothing
    # collides. Follows the root nixpkgs: its own pin saved no closure paths
    # and added a second full nixpkgs evaluation to every command.
    nightcap-android = {
      url = "github:CoderDayton/nightcap";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    stylix = {
      url = "github:nix-community/stylix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # Kept on its own nixpkgs: it builds from source, so a root bump would
    # mean recompiling instead of reusing the build already in the store.
    # Temporarily tracks PR #696 (picker scrolling performance) for testing;
    # switch back to github:yapfast/yapfast once it is merged.
    yapfast.url = "github:yapfast/yapfast/pull/696/head";
    llm-agents = {
      url = "github:numtide/llm-agents.nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    nix-index-database = {
      url = "github:nix-community/nix-index-database";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # SLSsteam hooks the Steam client and is loaded through LD_AUDIT by the
    # gaming module. It compiles locally with no cache, so it follows the root
    # nixpkgs like the other small builds.
    sls-steam = {
      url = "github:AceSLS/SLSsteam";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    # ACCELA, the Steam depot downloader from Enter the Wired. It packages an
    # AppImage, so it follows the root nixpkgs like nightcap.
    enter-the-wired = {
      url = "github:ciscosweater/enter-the-wired";
      inputs.nixpkgs.follows = "nixpkgs";
    };
  };

  outputs = {
    self,
    nixpkgs,
    home-manager,
    ...
  } @ inputs: let
    # The platform lives in the host directory, not here. hosts/nixos/default.nix
    # sets `nixpkgs.hostPlatform` from the same file, so the two cannot disagree
    # and `nixosSystem` needs no `system` argument.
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

    # Tooling outputs are not part of the system, so they take a plain package
    # set instead of `nixos.pkgs`: that keeps an error in any module from
    # breaking `nix fmt`/`nix develop`, and keeps the module system from having
    # to evaluate for outputs that do not need it. They are keyed by the host's
    # architecture, so `nix flake check` does not warn about systems that cannot
    # be built here.
    toolSystems = [system];
    forToolSystems = f: nixpkgs.lib.genAttrs toolSystems (s: f nixpkgs.legacyPackages.${s});

    # The same plain package set, for this host's architecture.
    pkgs = nixpkgs.legacyPackages.${system};

    # Opt a locally compiled package in to mold and a 32 KiB tcache during the
    # build without changing nixpkgs' stdenv (which would invalidate every
    # cached package). The Nix daemon does not inherit session variables;
    # mimalloc is not preloaded because it crashes CUDA's cicc.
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

    # Keyed by the host's platform because `toplevel` only builds for the
    # machine this configuration describes.
    checks.${system} = {
      # `nix flake check` builds the full system (use --no-build to stop after
      # evaluation).
      toplevel = nixos.config.system.build.toplevel;

      # The system never builds the standalone profile, so a change that only
      # breaks homeConfigurations."main@nixos" would otherwise go unnoticed
      # until someone built it by hand. `--no-build` still catches evaluation
      # errors, which is where an option the standalone path lacks shows up.
      home = self.homeConfigurations."main@nixos".activationPackage;

      # Fails when a tracked .nix file is not alejandra-formatted. The tools
      # only read, so the source is checked in place instead of being copied.
      formatting = pkgs.runCommandLocal "check-formatting" {nativeBuildInputs = [pkgs.alejandra];} ''
        alejandra --check ${./.}
        touch $out
      '';

      # Fails when a script does not match shfmt's style (tabs, no space after a
      # redirection). `--diff` prints the patch and exits non-zero; the check
      # only reads the copy, so `nix develop --command shfmt -w .` in the tree is
      # the fix. shfmt is not on the system PATH, which is why this is a check
      # and not a line in scripts/check.sh.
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

      # shellcheck lints the scripts home-manager installs and check.sh itself.
      # `git ls-files` is unavailable in the store copy, so every .sh file in
      # the tree is linted by path instead. The check runs from the copy's root
      # and passes -x so the screenshot scripts' `source=home/scripts/...`
      # directive resolves and the shared helper's definitions are visible.
      shellcheck = pkgs.runCommandLocal "check-shellcheck" {nativeBuildInputs = [pkgs.shellcheck];} ''
        cd ${./.}
        find . -name '*.sh' -print0 | xargs -0 --no-run-if-empty shellcheck -x
        # Same reason as the shellformat check: the hook has no .sh suffix.
        if [ -f .githooks/pre-commit ]; then shellcheck -x .githooks/pre-commit; fi
        touch $out
      '';

      # actionlint is the only check that reads the workflow files, so a bad
      # action input, a malformed `on:` block or a pin that no longer resolves
      # fails here instead of on the next push.
      workflows = pkgs.runCommandLocal "check-workflows" {nativeBuildInputs = [pkgs.actionlint];} ''
        cd ${./.}
        actionlint .github/workflows/*.yml
        touch $out
      '';

      # Hyprland reads hyprland.lua through `builtins.readFile`, which Nix sees
      # as an opaque string, so a syntax error in it would otherwise only
      # surface at login. `luac -p` would catch that but not a misspelled API
      # call (`hl.bindd` is valid Lua), so Hyprland's own parser is used: with
      # --verify-config it loads the real `hl` API and reports errors without
      # starting a compositor. The package comes from the configuration, not
      # pkgs.hyprland, so overriding systems.hyprland.package changes what is
      # verified instead of leaving the check on the old compositor. Every .lua
      # under home/programs/ is checked, so adding or renaming one needs no
      # change here.
      # `find -exec` reports its own status, not the command's, so the files are
      # walked explicitly and any failure is kept.
      lua = pkgs.runCommandLocal "check-lua" {nativeBuildInputs = [nixos.config.programs.hyprland.package];} ''
        export HOME=$TMPDIR XDG_RUNTIME_DIR=$TMPDIR
        failed=0
        while IFS= read -r -d "" f; do
          Hyprland --verify-config -c "$f" || failed=1
        done < <(find ${./home/programs} -name '*.lua' -print0)
        [ "$failed" -eq 0 ]
        touch $out
      '';
    };

    # `nix run .#check` runs the repository's own checks against the working
    # tree (a store copy could not see or dry-build uncommitted changes), so it
    # has to be invoked from inside the repository: check.sh locates the tree
    # with `git rev-parse --show-toplevel`.
    apps = forToolSystems (_: {
      check = {
        type = "app";
        program = "${./scripts/check.sh}";
        meta.description = "Run the repository's checks against the working tree (from inside the repository)";
      };
    });

    # `nix develop` provides the tools the checks use, plus jq and
    # desktop-file-utils for inspecting what the configuration generates, and
    # nvd for diffing two store closures after a rebuild.
    #
    # `nix develop .#ci` is the shell GitHub Actions uses, and it deliberately
    # holds only the tools `scripts/check.sh` runs itself. The lint, shellcheck,
    # shfmt and actionlint checks are run by `nix build` from the `checks`
    # output, so their tools arrive from nixpkgs, which cache.nixos.org serves.
    # The default shell keeps the heavy extras for the local run: `nix-index` is
    # not in cache.nixos.org (it is built against the chaotic cache), so
    # carrying it into CI meant compiling it on every cold runner.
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

    # Standalone home-manager output. The system applies the same modules via
    # home-manager.users.main (hosts/nixos/home-manager.nix); this entry only
    # exists so the profile can be built/evaluated on its own. stylix's home
    # module is part of that: the system gets it from nixosModules.stylix, but
    # home/programs/* enable stylix targets, so without it here the standalone
    # profile would build with those targets unthemed.
    homeConfigurations."main@nixos" = home-manager.lib.homeManagerConfiguration {
      # Reuse the system's package set so both paths see identical packages.
      inherit (nixos) pkgs;
      extraSpecialArgs = {inherit inputs localBuild;};
      modules = [
        ./home/nixos.nix
        inputs.stylix.homeModules.stylix
        # Home-manager applies stylix targets (Noctalia among them) only when
        # its own stylix module is enabled. Importing the system's stylix module
        # keeps a standalone build themed like home-manager.users.main and
        # cannot drift from it the way a copied set of values would.
        ./modules/desktop/stylix.nix
        # pkgs comes from the system and already carries stylix's NixOS
        # overlays; letting the home module add them again patches each
        # package twice (gtksourceview's postFixup copies stylix.xml twice) and
        # the double-patched derivation fails to build.
        {stylix.overlays.enable = false;}
      ];
    };
  };
}
