# Coding-agent tooling: the freebuff sandbox.
# Background: docs/agents.md
{
  pkgs,
  inputs,
  ...
}: let
  freebuff = inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system}.freebuff;

  # seccomp-filter.c compiles to a classic-BPF deny-list for `bwrap --seccomp`;
  # compiled at build time so the wrapper needs no compiler at runtime.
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

  # Sandboxed front end: binary, filter, share parser and notifier are
  # interpolated, so it works in any shell.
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

  # A bare `freebuff` is the sandbox; `freebuff-raw` is the escape hatch.
  freebuff-sandbox = pkgs.writeShellScriptBin "freebuff" ''
    exec ${freebuff-box}/bin/freebuff-box "$@"
  '';

  freebuff-raw = pkgs.writeShellScriptBin "freebuff-raw" ''
    exec ${freebuff}/bin/freebuff "$@"
  '';
in {
  environment.systemPackages = [
    # Sandboxed front end and raw escape hatch.
    freebuff-sandbox
    freebuff-raw
    freebuff-box
    pkgs.alejandra
    pkgs.nix-output-monitor
  ];
}
