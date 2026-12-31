# Music stack notes

Background moved out of `modules/music/default.nix` (and its `scripts/`) and the
music parts of `README.md`. Commands stay in `README.md` and the `nixos-music`
skill.

## Pieces

MPD is the daemon, rmpc its terminal client, mpd-mpris bridges it to the
MPRIS/media-key setup in `modules/desktop/session.nix`, and two scrobblers submit
what MPD plays: listenbrainz-mpd and mpdscribble (Last.fm). `beet` imports and
retags downloads; `music-fetch` and `music-retag` wrap the scripts; `blissify`
builds smart playlists.

## Credentials outside the store

The generated configuration goes into the world-readable Nix store, so
`modules/music/default.nix` only names paths:

- ListenBrainz token: `~/.config/listenbrainz-mpd/token`.
- Last.fm password: `~/.config/mpdscribble/lastfm-password`. The public Last.fm
  username `Kobycwri` is set in the host user file, `hosts/nixos/user.nix`.
- AcoustID key for beets' chroma plugin: `~/.config/beets/acoustid-key`
  (README command creates it, mode 0600).

systemd skips each unit while its file is missing or empty (`ExecCondition =
test -s`; exit code 1 makes systemd skip without marking the unit failed), so a
fresh profile does not crash-loop before credentials are added. For
listenbrainz-mpd, restart after writing the token:
`systemctl --user restart listenbrainz-mpd`. mpdscribble's own `ExecStartPre`
fails when the password file is missing, so its `ExecCondition` runs first;
Last.fm has no revocable token, so a wrong password shows as an auth error in
the journal.

## Wrappers and local packages

- `music-retag` sources `music-common.sh` from its own directory, so the
  wrappers use a store copy of the whole `modules/music/scripts` directory, not
  one file on its own. Same for `music-fetch`. They are executed from that
  store copy rather than `~/.scripts`, which the agent sandbox does not have.
  The module also links all four scripts into `~/.scripts` from `home.file`.
- `blissify` is not in nixpkgs (the `bliss` package there is the graph
  automorphism tool), and its C dependencies prevent a prebuilt binary. Version
  0.6.2 moved to bliss-audio 0.14 / ffmpeg-next 9.1, matching nixpkgs'
  `ffmpeg_9`; 0.6.0/0.6.1 needed ffmpeg-next 8.0 and did not compile against
  FFmpeg 8.1 headers, so 0.5.6 was held until 0.6.2 fixed it. It builds with
  `localBuild`; tests need sample files and an MPD instance, so `doCheck =
  false`.
- `blissify` warns on every call when `MPD_HOST`/`MPD_PORT` are unset before
  falling back to `127.0.0.1:6600`. One wrapper (`blissifyCli`) keeps that
  default explicit for the timer, the rmpc keybind, shells and music-fetch; a
  value already set in the environment still wins.
- `beets` package override: discogs-client 2.10's `setup.py` names its
  distribution `python3-discogs_client`, but the nixpkgs pin still sets pname
  to `discogs-client`, so `pythonMetadataCheckPhase` fails and beets' discogs
  plugin cannot build (nixpkgs#607333). Apply upstream's fix (nixpkgs#607330)
  until nixos-unstable carries it.
- `listenbrainz-mpd` patch (`listenbrainz-mpd-restart.patch`): upstream 2.6.1
  treats a seek back to the start as a resume, whether it happens after a pause
  or while playing, so the second play is never submitted while mpdscribble
  scrobbles it. The patch adds mpdscribble's repeated-song heuristic (the
  position jumps to within 1 s after more than 5 s and 1% of the track played),
  keeps the pre-pause position while paused, and starts a new listen when the
  current song restarts. Drop it once upstream handles restarts.
- `home.packages`: rmpc, yt-dlp, chromaprint (`fpcalc` for beets' chroma
  plugin; beets' wrapper does not put it on PATH), python3 (music-retag's
  AcoustID pass is a stdlib script; coding.nix also installs Python, but the
  music tooling should not depend on it), `blissifyCli`, and the
  `music-fetch`/`music-retag` wrappers.

## MPD, beets and blissify

- MPD music directory `~/Music`, `audio_output` type `pipewire` (the pulse
  compat socket stays enabled for Pulse-only clients), `auto_update "yes"` to
  pick up files without a manual update. `mpd.Service.Restart = "on-failure"`
  so a crash does not leave the player down until the next login.
- mpd-mpris: MPD has no MPRIS of its own; without it MPD would not be a
  playerctl target and the media keys would ignore it. When MPD stops,
  mpd-mpris logs the lost connection and exits with status 0, so
  `Restart=on-failure` leaves it down until the next login;
  `mpd-mpris.Service.Restart = "always"` restarts it and it reconnects when
  MPD is back. It also writes the current cover to a temporary file and exposes
  it as `mpris:artUrl` (`file://...`), which `now-playing.sh` writes (decoded)
  into `$XDG_RUNTIME_DIR/now-playing/art` for the side peek; `music-note.png` is
  the fallback.
- MPD side peek, bar label and song-change toast: `now-playing.service`
  (`modules/desktop/session.nix`) runs `modules/desktop/scripts/now-playing.sh`,
  which follows MPD only (`playerctl --player=mpd`), writes status, title,
  artist, album, cover and the `bar.json` used by the bar's `custom/mpris`
  label,   sends one replaced compact 300 px wide top-centre mako toast below the bar
  per new playing track (up to 104 px high) with a 48 px cover, an 11 pt bold
  title and 11 pt `artist — album`, with no countdown bar or time label
  (styled by the `app-name="Now playing"` criteria in `shell.nix`), and
  signals the wrapped Waybar process. The
  right-edge `side-peek.service` calls `side-peek.sh` on pointer enter/leave to
  show the state as the `app-name=Peek` cover card; the bar label and the card
  are MPD-only, so video players never put art or a title there. Pause/resume
  updates the bar but sends no toast; a stop clears the state and lets a replay
  notify again. Videos never produce this toast.
- beets (`programs.beets`): `beet import` copies downloads into the library MPD
  serves and rewrites tags, so ListenBrainz and Last.fm map listens instead of
  showing unmatched. `plugins` replaces beets' default list (which is
  `musicbrainz`; leaving it out disables every lookup, so autotagging would
  only fall back to yt-dlp's tags). `chroma` identifies audio by fingerprint
  through AcoustID (rescues "Song (Official Video)" titles); `beet mbsync`
  writes MusicBrainz IDs; `fetchart` covers albums without art; `embedart`
  puts the image in the files (what rmpc reads) and `embedart.ifempty = true`
  keeps an existing cover on re-import; `move` puts files under `~/Music`.
  Directory `~/Music`, library `~/.local/share/beets/library.db`.
- mpdscribble journals failed scrobbles under `~/.local/share/mpdscribble`;
  nothing else creates it, so an activation step runs `mkdir -p` (`~/Music`
  comes from `xdg.userDirs.createDirectories` in `modules/core/home.nix`).
  `mpdscribble.Service.Restart = "on-failure"`.
- blissify analysis: database is blissify's own SQLite files under
  `~/.config/bliss-rs`. The daily timer initializes it on first run (or when
  `config.json`/`songs.db` is missing) and afterwards analyzes only new paths.
  It starts after MPD so login does not race the daemon. `ExecStart` is
  `~/.scripts/blissify-sync.sh`; systemd units do not inherit the login PATH,
  so the unit sets `BLISSIFY` to the wrapper; the script also runs by hand and
  falls back to PATH. `OnStartupSec = 2min`, `Persistent = true`. The unit runs
  at Nice 19 with idle I/O so a scan cannot slow a game or interactive work.
- rmpc config: foot implements Sixel but not the Kitty graphics protocol, which
  rmpc tries first with the default method, so `album_art.method = Sixel`
  (max 700×700). `S` queues songs close to the current one with
  `blissify playlist 30`; `clear` stays false so default keybinds remain. rmpc
  takes the description as `Option` and RON does not wrap a bare string in
  `Some`, so 0.11 fails to load without `Some(...)`.
