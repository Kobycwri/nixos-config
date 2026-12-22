# Coding-agent tooling: freebuff comes from the llm-agents flake input, and
# nix-index-database supplies a prebuilt index so `nix-locate` and
# command-not-found answer without building the index on this machine.
{
  pkgs,
  inputs,
  ...
}: let
  freebuff = inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.freebuff;

  # The syscall filter, compiled once at build time: seccomp-filter.c builds a
  # deny-list with libseccomp and exports it as classic BPF, which is the form
  # `bwrap --seccomp` wants. Doing it here keeps the wrapper free of a
  # compile step at runtime and pins the filter to the system generation.
  freebuff-seccomp-filter = pkgs.stdenv.mkDerivation {
    pname = "freebuff-seccomp-filter";
    version = "1";
    src = ./seccomp-filter.c;
    dontUnpack = true;
    buildInputs = [pkgs.libseccomp];
    buildPhase = ''
      runHook preBuild
      $CC -O2 -Wall -o filter "$src" -lseccomp
      runHook postBuild
    '';
    installPhase = ''
      runHook preInstall
      mkdir -p $out
      ./filter $out/filter.bpf
      runHook postInstall
    '';
    meta.description = "Seccomp deny-list for the freebuff sandbox, as classic BPF";
  };

  # The sandboxed front end. The binary and the filter are interpolated rather
  # than looked up on PATH, so the wrapper works in any shell, the share parser
  # is spliced in from freebuff-share.sh and the turn-finished notifier from
  # freebuff-notify.sh. What it keeps and what it hides is documented in
  # freebuff-box.sh itself.
  freebuff-box = pkgs.writeShellApplication {
    name = "freebuff-box";
    runtimeInputs = [pkgs.bubblewrap pkgs.coreutils pkgs.findutils pkgs.git pkgs.libnotify];
    text =
      builtins.replaceStrings
      ["@freebuff@" "@seccomp_filter@" "@share_lib@" "@notify_lib@"]
      [
        "${freebuff}/bin/freebuff"
        "${freebuff-seccomp-filter}/filter.bpf"
        (builtins.readFile ./freebuff-share.sh)
        (builtins.readFile ./freebuff-notify.sh)
      ]
      (builtins.readFile ./freebuff-box.sh);
  };

  # A bare `freebuff` is the sandbox in every shell, script and desktop entry.
  # An alias only covered nushell, so bash or a launcher started the raw binary
  # with the real home directory. The raw binary stays reachable by name.
  freebuff-sandbox = pkgs.writeShellScriptBin "freebuff" ''
    exec ${freebuff-box}/bin/freebuff-box "$@"
  '';

  freebuff-raw = pkgs.writeShellScriptBin "freebuff-raw" ''
    exec ${freebuff}/bin/freebuff "$@"
  '';
in {
  imports = [
    inputs.nix-index-database.nixosModules.nix-index
  ];

  environment.systemPackages = [
    # The sandboxed front end and the raw escape hatch, both named explicitly;
    # freebuff itself comes from the flake input above.
    freebuff-sandbox
    freebuff-raw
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
