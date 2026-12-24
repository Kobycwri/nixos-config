# Shared Proton builds for Steam, faugus-launcher and heroic: none of the three
# can be pointed at an existing Proton tree, so it is linked into Steam's
# compatibilitytools.d once instead of each launcher downloading its own copy.
#
# CachyOS comes from the chaotic input, GE from nixpkgs, so both are pinned by
# flake.lock: updating either input is what moves Proton. This host keeps the
# x86-64-v3 CachyOS build; the generic build is only a fallback so the profile
# still evaluates on CPUs without AVX2.
{
  config,
  lib,
  pkgs,
  inputs,
  localBuild,
  ...
}: let
  system = pkgs.stdenv.hostPlatform.system;
  protonCachyos = pkgs.proton-cachyos-bin_x86_64_v3 or pkgs.proton-cachyos-bin;

  # The same SLSsteam derivation modules/gaming/default.nix loads into Steam
  # through LD_AUDIT. ASSella does not read that environment variable: it only
  # detects SLSsteam at ~/.local/share/SLSsteam/SLSsteam.so and offers the
  # Headcrab installer (unsupported on NixOS) when the file is missing. A link
  # to the store binary makes ASSella detect it and treat it as Nix-managed.
  slsSteam = localBuild pkgs (inputs.sls-steam.packages.${system}.sls-steam.overrideAttrs (old: {
    patches = (old.patches or []) ++ [../../modules/gaming/sls-steam-no-notifications.patch];
  }));

  # Headcrab's installer downloads the steamnetsock-patch library to this path
  # as part of its SLSsteam install; this profile replaces Headcrab, and
  # ASSella's Netsock tile only writes the per-game launch line (its own copy
  # of the library was missing, leaving the line pointing at nothing). Build
  # the library from the pinned source; update rev and hash together.
  netsock = localBuild pkgs (pkgs.runCommand "steamnetsock-patch" {
      nativeBuildInputs = [pkgs.gcc];
      src = pkgs.fetchFromGitHub {
        owner = "yesyes0649";
        repo = "steamnetsock-patch";
        rev = "debc68203bee5bad0f8740a7aefa0e988b951d8d";
        hash = "sha256-77jQSgMaalItdf50dT1ASTmRUae+K/2D99ASd8Lgwg0=";
      };
    } ''
      mkdir -p $out/lib
      gcc -O3 -shared -fPIC $NIX_CFLAGS_LINK -o $out/lib/netsock.so $src/steamclient_audit.c -ldl
    '');
in {
  home = {
    file = {
      ".local/share/SLSsteam/SLSsteam.so".source = "${slsSteam}/SLSsteam.so";

      ".local/share/Steam/compatibilitytools.d/Proton-CachyOS".source =
        protonCachyos.steamcompattool;

      ".local/share/Steam/compatibilitytools.d/Proton-GE".source =
        pkgs.proton-ge-bin.steamcompattool;
    };

    activation = {
      # ASSella's Netsock launch option loads this file into the game process;
      # keep it at the path Headcrab installs it to on every switch.
      install-netsock = lib.hm.dag.entryAfter ["writeBoundary"] ''
        ${pkgs.coreutils}/bin/install -Dm644 ${netsock}/lib/netsock.so \
          "${config.xdg.configHome}/SLSsteam/tools/netsock/netsock.so"
      '';

      # The old ACCELA AppImage shipped steam_headers.db read-only (0444), and
      # both ACCELA and ASSella copy or move it with copy2/move, which keeps that
      # mode in ~/.local/share/ACCELA. Every cache write then fails with
      # "attempt to write a readonly database". Make the user-owned copy and its
      # db/ directory writable, both at the legacy root path (before ASSella's
      # first-run move) and at the new db/ path.
      fix-accela-db-permissions = lib.hm.dag.entryAfter ["writeBoundary"] ''
        accelaData="${config.xdg.dataHome}/ACCELA"
        for dbFile in "$accelaData/steam_headers.db" "$accelaData/db/steam_headers.db"; do
          if [ -e "$dbFile" ]; then
            ${pkgs.coreutils}/bin/chmod u+rw "$dbFile"
          fi
        done
        if [ -d "$accelaData/db" ]; then
          ${pkgs.coreutils}/bin/chmod u+rwx "$accelaData/db"
        fi
      '';
    };
  };
}
