# Local music: MPD is the daemon, rmpc its terminal client, mpd-mpris bridges it
# to the MPRIS/media-key setup in home/programs/default.nix, and two scrobblers
# submit what MPD plays: listenbrainz-mpd and mpdscribble (Last.fm).
#
# Neither credential may be in this file: the generated configuration goes into
# the world-readable Nix store, so this file only names paths. The ListenBrainz
# token lives in ~/.config/listenbrainz-mpd/token and the Last.fm password in
# ~/.config/mpdscribble/lastfm-password. systemd skips each unit while its file
# is missing or empty, so a fresh profile does not get a crash-loop before the
# credentials are added. Last.fm usernames are public, so that one stays here.
{
  pkgs,
  config,
  lib,
  localBuild,
  ...
}: let
  tokenFile = "${config.xdg.configHome}/listenbrainz-mpd/token";
  lastfmPasswordFile = "${config.xdg.configHome}/mpdscribble/lastfm-password";

  # music-retag sources music-common.sh from its own directory, so the wrappers
  # need a store copy of the whole scripts directory, not one file on its own.
  scriptsDir = ../scripts;

  # blissify is not in nixpkgs (the `bliss` package there is the graph
  # automorphism tool), and its C dependencies are why it cannot be fetched as
  # a prebuilt binary. 0.6.2 moved to bliss-audio 0.14 / ffmpeg-next 9.1,
  # which matches nixpkgs' ffmpeg_9; 0.6.0 and 0.6.1 required ffmpeg-next 8.0,
  # which did not compile against the FFmpeg 8.1 headers, so 0.5.6 was held
  # until 0.6.2 fixed that dependency.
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

  # blissify warns on every call when MPD_HOST/MPD_PORT are unset, before
  # falling back to 127.0.0.1:6600. One wrapper keeps that default explicit
  # for the timer, the rmpc keybind, shells and music-fetch; a value already
  # set in the environment still wins.
  blissifyCli = pkgs.writeShellScriptBin "blissify" ''
    export MPD_HOST="''${MPD_HOST:-127.0.0.1}"
    export MPD_PORT="''${MPD_PORT:-6600}"
    exec "${blissify}/bin/blissify" "$@"
  '';

  # discogs-client 2.10's setup.py names its distribution
  # python3-discogs_client, but the nixpkgs pin still sets pname to
  # discogs-client. pythonMetadataCheckPhase then fails and beets' discogs
  # plugin cannot build (nixpkgs#607333). Apply the upstream master fix
  # (NixOS/nixpkgs#607330) here until nixos-unstable carries it.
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
          # The native plugin talks to PipeWire directly; the pulse-compat
          # socket stays enabled for clients that only speak PulseAudio.
          type "pipewire"
          name "PipeWire"
        }

        # Pick up files added to ~/Music without a manual update.
        auto_update "yes"
      '';
    };

    # MPD has no MPRIS of its own; without this it would not be a playerctl
    # target and the existing media keys would ignore it.
    mpd-mpris.enable = true;

    listenbrainz-mpd = {
      enable = true;
      # It treats a seek back to the start after a pause as a resume, so the
      # second play is never submitted while mpdscribble scrobbles it. The
      # patch adds mpdscribble's repeated-song heuristic; drop it once upstream
      # handles restarts.
      package = localBuild pkgs (pkgs.listenbrainz-mpd.overrideAttrs (old: {
        patches = (old.patches or []) ++ [./listenbrainz-mpd-restart.patch];
      }));
      settings.submission.token_file = tokenFile;
    };

    # Last.fm's scrobble handshake takes the account password itself; it has no
    # revocable per-application token, which is the only reason this secret is
    # weaker than the ListenBrainz one. mpdscribble is the MPD client for it and
    # runs alongside listenbrainz-mpd rather than replacing it.
    mpdscribble = {
      enable = true;
      endpoints."last.fm" = {
        username = "Kobycwri";
        passwordFile = lastfmPasswordFile;
      };
    };
  };

  # mpdscribble journals failed scrobbles under ~/.local/share/mpdscribble, and
  # nothing else creates that directory. (~/Music comes from
  # xdg.userDirs.createDirectories in home/common.nix.)
  home.activation.create-mpdscribble-directory = lib.hm.dag.entryAfter ["writeBoundary"] ''
    ${pkgs.coreutils}/bin/mkdir -p "${config.xdg.dataHome}/mpdscribble"
  '';

  # rmpc plays, yt-dlp fetches audio into a staging directory. beets itself is
  # installed by programs.beets below. music-fetch and music-retag are the repo
  # scripts, executed from a store copy of the whole scripts directory (so
  # music-common.sh sits beside music-retag.sh) rather than ~/.scripts, which
  # the agent sandbox does not have.
  home.packages = [
    pkgs.rmpc
    pkgs.yt-dlp
    # beets' chroma plugin fingerprints through fpcalc, and beets' wrapper does
    # not put it on PATH.
    pkgs.chromaprint
    # music-retag's AcoustID pass is a stdlib Python script; coding.nix also
    # puts python3 in the profile, but the music tooling should not depend on it.
    pkgs.python3
    blissifyCli
    (pkgs.writeShellScriptBin "music-fetch" ''
      exec "${scriptsDir}/music-fetch.sh" "$@"
    '')
    (pkgs.writeShellScriptBin "music-retag" ''
      exec "${scriptsDir}/music-retag.sh" "$@"
    '')
  ];

  # `beet import` copies downloads into the library MPD already serves and
  # rewrites their tags, which is what lets ListenBrainz and Last.fm map the
  # listens instead of showing them as unmatched. `plugins` replaces beets'
  # default list instead of extending it, and that default is `musicbrainz`:
  # leaving it out disables every lookup, so autotagging only ever falls back to
  # the tags yt-dlp copied from the page. chroma then identifies the audio by
  # fingerprint through AcoustID, which is what rescues a music video whose
  # title is "Song (Official Video)"; `beet mbsync` writes the MusicBrainz IDs.
  # fetchart covers albums that arrive without art (yt-dlp embeds its own);
  # embedart puts the chosen image inside the files, which is what rmpc reads.
  # Only fill a missing cover: re-importing a file must keep the cover already
  # embedded in it (yt-dlp's page thumbnail or a corrected one).
  # move is what puts the files under ~/Music at all.
  programs.beets = {
    enable = true;
    package = beetsPackage;
    settings = {
      directory = "${config.home.homeDirectory}/Music";
      library = "${config.home.homeDirectory}/.local/share/beets/library.db";
      import.move = true;
      plugins = ["musicbrainz" "chroma" "mbsync" "fetchart" "embedart"];
      embedart.ifempty = true;
    };
  };

  systemd.user = {
    services = {
      # A crash otherwise leaves the player down until the next login or
      # switch; systemd retries a failed start and then gives up.
      mpd.Service.Restart = "on-failure";

      # Exit code 1 from ExecCondition makes systemd skip the unit without
      # marking it failed; `test -s` covers both "not created yet" and "created
      # empty". After writing the token, start it with:
      #   systemctl --user restart listenbrainz-mpd
      listenbrainz-mpd.Service.ExecCondition = "${pkgs.coreutils}/bin/test -s %E/listenbrainz-mpd/token";

      # mpdscribble's own ExecStartPre substitutes the password with
      # replace-secret, which fails when the file does not exist, so it needs the
      # same skip; ExecCondition runs before that ExecStartPre. Last.fm has no
      # token to revoke, so a wrong password shows up as an authentication error
      # in the journal rather than as a unit that will not start.
      mpdscribble.Service.ExecCondition = "${pkgs.coreutils}/bin/test -s %E/mpdscribble/lastfm-password";
      mpdscribble.Service.Restart = "on-failure";

      # The analysis database is blissify's own SQLite files under
      # ~/.config/bliss-rs. The timer initializes it on the first run (or when
      # config.json or songs.db is missing) and afterwards only analyzes paths
      # added since the previous run. It starts after MPD so a login does not
      # race the daemon the analysis reads from.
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
          # The script is also runnable by hand, so it falls back to PATH; systemd
          # units do not inherit the login shell's PATH, hence the absolute path.
          # The path is the wrapper from home.packages, which supplies the
          # MPD_HOST/MPD_PORT defaults like it does for rmpc and music-fetch.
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

  # foot implements Sixel but not the Kitty graphics protocol, which is what
  # rmpc tries first with the default method; without this the cover stays blank.
  # `S` queues songs close to the current one; rmpc keeps the default keybinds
  # because clear is false, so this only adds the one binding.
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
                    // rmpc takes this as Option, and RON does not wrap a bare
                    // string in Some on its own; 0.11 fails to load without it.
                    description: Some("Queue songs similar to the current one"),
                ),
            },
        ),
    )
  '';
}
