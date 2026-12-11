# Local music: MPD is the daemon, rmpc its terminal client, mpd-mpris bridges it
# to the MPRIS/media-key setup in home/programs/default.nix, and
# listenbrainz-mpd scrobbles what MPD plays.
#
# The ListenBrainz user token is a secret, so it is deliberately not in this
# file: `services.listenbrainz-mpd.settings` is generated into the world-readable
# Nix store, so it only names `submission.token_file`, and the token itself
# lives in ~/.config/listenbrainz-mpd/token outside the store. systemd skips the
# unit while that file is missing or empty, so a fresh profile does not get a
# crash-loop before the token is added.
{
  pkgs,
  config,
  lib,
  ...
}: let
  tokenFile = "${config.xdg.configHome}/listenbrainz-mpd/token";
in {
  services = {
    mpd = {
      enable = true;
      musicDirectory = "${config.home.homeDirectory}/Music";

      extraConfig = ''
        audio_output {
          type "pulse"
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
      settings.submission.token_file = tokenFile;
    };
  };

  # Exit code 1 from ExecCondition makes systemd skip the unit without marking
  # it failed; `test -s` covers both "not created yet" and "created empty".
  # After writing the token, start it with:
  #   systemctl --user restart listenbrainz-mpd
  systemd.user.services.listenbrainz-mpd.Service.ExecCondition = "${pkgs.coreutils}/bin/test -s %E/listenbrainz-mpd/token";

  # MPD logs an exception and serves an empty library when music_directory does
  # not exist, so create it before the daemon starts. Home-manager's own
  # ExecStartPre only creates the data and playlist directories.
  home.activation.create-music-directory = lib.hm.dag.entryAfter ["writeBoundary"] ''
    ${pkgs.coreutils}/bin/mkdir -p "${config.home.homeDirectory}/Music"
  '';

  # rmpc plays, yt-dlp fetches audio into a staging directory. beets itself is
  # installed by programs.beets below.
  home.packages = [pkgs.rmpc pkgs.yt-dlp];

  # `beet import` copies downloads into the library MPD already serves and
  # rewrites their tags, which is what lets ListenBrainz map the listens
  # instead of showing them as unmatched; `beet mbsync` then adds the
  # MusicBrainz IDs. move is what puts the files under ~/Music at all.
  programs.beets = {
    enable = true;
    settings = {
      directory = "${config.home.homeDirectory}/Music";
      library = "${config.home.homeDirectory}/.local/share/beets/library.db";
      import.move = true;
      plugins = ["mbsync"];
    };
  };

  # foot implements Sixel but not the Kitty graphics protocol, which is what
  # rmpc tries first with the default method; without this the cover stays blank.
  xdg.configFile."rmpc/config.ron".text = ''
    // foot speaks Sixel, not Kitty graphics.
    (
        album_art: (
            method: Sixel,
            max_size_px: (width: 700, height: 700),
        ),
    )
  '';
}
