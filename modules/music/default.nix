# Local music: MPD, rmpc, scrobblers, beets and blissify.
# Credentials live outside the store. Background: docs/music.md
{config, ...}: {
  home-manager.users.${config.primaryUser} = {
    pkgs,
    config,
    lib,
    localBuild,
    ...
  }: let
    tokenFile = "${config.xdg.configHome}/listenbrainz-mpd/token";
    lastfmPasswordFile = "${config.xdg.configHome}/mpdscribble/lastfm-password";

    # Store copy of this module's scripts so music-retag finds music-common.sh.
    scriptsDir = ./scripts;

    # blissify 0.6.2, built locally (not in nixpkgs). Details: docs/music.md.
    blissify = localBuild pkgs (pkgs.rustPlatform.buildRustPackage rec {
      pname = "blissify";
      version = "0.6.2";
      src = pkgs.fetchCrate {
        inherit pname version;
        hash = "sha256-UM2ydgKPWkEpAeU9rkW2flVUE+RQ0eJJW+FzFj4vnpU=";
      };
      cargoHash = "sha256-YM/oTpdeuJO1Dj7XrURdqfu+OZ7EA8ABoZkcYgBjFRQ=";
      nativeBuildInputs = [pkgs.pkg-config pkgs.rustPlatform.bindgenHook];
      buildInputs = [pkgs.ffmpeg_9.dev pkgs.ffmpeg_9 pkgs.sqlite];
      # Upstream's test suite needs sample files and an MPD instance; the
      # installed binary is exercised by the analysis timer instead.
      doCheck = false;
      meta = {
        description = "Make smart playlists from an MPD library using bliss";
        homepage = "https://github.com/Polochon-street/blissify-rs";
        license = lib.licenses.gpl3Only;
        mainProgram = "blissify";
      };
    });

    # Export MPD defaults so blissify does not warn; existing env wins.
    blissifyCli = pkgs.writeShellScriptBin "blissify" ''
      export MPD_HOST="''${MPD_HOST:-127.0.0.1}"
      export MPD_PORT="''${MPD_PORT:-6600}"
      exec "${blissify}/bin/blissify" "$@"
    '';

    # Fix discogs-client's pname until nixpkgs#607330 lands (docs/music.md).
    beetsPackage = pkgs.python3Packages.toPythonApplication (
      pkgs.python3Packages.beets.override {
        discogs-client = pkgs.python3Packages.discogs-client.overrideAttrs {
          pname = "python3-discogs-client";
        };
      }
    );
  in {
    services = {
      mpd = {
        enable = true;
        musicDirectory = "${config.home.homeDirectory}/Music";

        extraConfig = ''
          audio_output {
            # Talk to PipeWire directly; pulse-compat stays for Pulse-only clients.
            type "pipewire"
            name "PipeWire"
          }

          # Pick up files added to ~/Music without a manual update.
          auto_update "yes"
        '';
      };

      # MPD has no MPRIS; mpd-mpris makes it a media-key target.
      mpd-mpris.enable = true;

      listenbrainz-mpd = {
        enable = true;
        # Patch: count a restart after pause as a new listen (docs/music.md).
        package = localBuild pkgs (pkgs.listenbrainz-mpd.overrideAttrs (old: {
          patches = (old.patches or []) ++ [./listenbrainz-mpd-restart.patch];
        }));
        settings.submission.token_file = tokenFile;
      };

      # Last.fm uses the account password (no revocable token).
      mpdscribble = {
        enable = true;
        endpoints."last.fm" = {
          passwordFile = lastfmPasswordFile;
        };
      };
    };

    home = {
      # Scripts linked into ~/.scripts (blissify-analyze calls blissify-sync.sh).
      file = {
        ".scripts/blissify-sync.sh".source = ./scripts/blissify-sync.sh;
        ".scripts/music-common.sh".source = ./scripts/music-common.sh;
        ".scripts/music-fetch.sh".source = ./scripts/music-fetch.sh;
        ".scripts/music-retag.sh".source = ./scripts/music-retag.sh;
      };

      # mpdscribble journals here; nothing else creates the directory.
      activation.create-mpdscribble-directory = lib.hm.dag.entryAfter ["writeBoundary"] ''
        ${pkgs.coreutils}/bin/mkdir -p "${config.xdg.dataHome}/mpdscribble"
      '';

      # rmpc, yt-dlp, beets deps, blissify and the script wrappers.
      packages = [
        pkgs.rmpc
        pkgs.yt-dlp
        # fpcalc for beets' chroma plugin (not put on PATH by beets).
        pkgs.chromaprint
        # music-retag's AcoustID pass is a stdlib Python script.
        pkgs.python3
        blissifyCli
        (pkgs.writeShellScriptBin "music-fetch" ''
          exec "${scriptsDir}/music-fetch.sh" "$@"
        '')
        (pkgs.writeShellScriptBin "music-retag" ''
          exec "${scriptsDir}/music-retag.sh" "$@"
        '')
      ];
    };

    # beets: `plugins` replaces the default list (musicbrainz), so keep it and
    # add chroma, mbsync, fetchart, embedart; details: docs/music.md.
    programs.beets = {
      enable = true;
      package = beetsPackage;
      settings = {
        directory = "${config.home.homeDirectory}/Music";
        library = "${config.home.homeDirectory}/.local/share/beets/library.db";
        import.move = true;
        plugins = ["musicbrainz" "chroma" "mbsync" "fetchart" "embedart"];
        # Keep an existing cover on re-import.
        embedart.ifempty = true;
      };
    };

    systemd.user = {
      services = {
        # Retry a crash instead of staying down until the next login.
        mpd.Service.Restart = "on-failure";

        # mpd-mpris exits 0 when MPD stops, so on-failure never restarts it.
        mpd-mpris.Service.Restart = lib.mkForce "always";

        # Exit 1 skips the unit while the token file is missing or empty;
        # after adding it: systemctl --user restart listenbrainz-mpd
        listenbrainz-mpd.Service.ExecCondition = "${pkgs.coreutils}/bin/test -s %E/listenbrainz-mpd/token";

        # Same skip for the password file (ExecCondition runs before
        # ExecStartPre); a wrong password shows as an auth error.
        mpdscribble.Service.ExecCondition = "${pkgs.coreutils}/bin/test -s %E/mpdscribble/lastfm-password";
        mpdscribble.Service.Restart = "on-failure";

        # Daily analysis of new MPD paths; the first run initializes the database
        # under ~/.config/bliss-rs. Starts after MPD.
        blissify-analyze = {
          Unit = {
            Description = "Analyze the MPD library for blissify";
            After = ["mpd.service"];
          };
          Service = {
            Type = "oneshot";
            # Keep the library scan at the lowest CPU and I/O priority so it
            # cannot slow a game or interactive work.
            Nice = 19;
            IOSchedulingClass = "idle";
            ExecStart = "${config.home.homeDirectory}/.scripts/blissify-sync.sh";
            # Use the wrapper from home.packages (MPD defaults, absolute path).
            Environment = ["BLISSIFY=${blissifyCli}/bin/blissify"];
          };
        };
      };

      timers.blissify-analyze = {
        Unit.Description = "Daily blissify analysis";
        Timer = {
          OnCalendar = "daily";
          OnStartupSec = "2min";
          Persistent = true;
        };
        Install.WantedBy = ["timers.target"];
      };
    };

    # foot speaks Sixel, not Kitty graphics; `S` queues 30 similar songs.
    xdg.configFile."rmpc/config.ron".text = ''
      // foot speaks Sixel, not Kitty graphics.
      (
          album_art: (
              method: Sixel,
              max_size_px: (width: 700, height: 700),
          ),
          keybinds: (
              global: {
                  "S": ExternalCommand(
                      command: ["${blissifyCli}/bin/blissify", "playlist", "30"],
                      // rmpc needs Some(...) around a bare string.
                      description: Some("Queue songs similar to the current one"),
                  ),
              },
          ),
      )
    '';
  };
}
