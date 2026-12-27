---
name: nixos-music
description: >
  Work on the local music stack: MPD/rmpc, beets imports and retagging,
  ListenBrainz and Last.fm scrobbling, blissify and the music-* wrappers. Use
  when fetching, retagging, debugging a scrobble, or running the library tools
  from the agent sandbox.
---

# The music stack

## Layout

- `~/Music` is the library: MPD's `musicDirectory`, beets' `directory`, and
  where `beet import` moves downloads.
- beets' config is a store symlink from `modules/music/default.nix`; the
  database is `~/.local/share/beets/library.db`.
- Credentials live outside the store, mode 0600:
  `~/.config/beets/acoustid-key`,
  `~/.config/listenbrainz-mpd/token`,
  `~/.config/mpdscribble/lastfm-password`. `post-switch.sh` reports missing
  ones as skips and a wrong mode as a failure.
- User units: `mpd`, `mpd-mpris`, `listenbrainz-mpd`, `mpdscribble` and
  `blissify-analyze.timer`. The two scrobblers are skipped by systemd until
  their credential file exists and is non-empty; that is not a failed unit.
- `music-fetch` and `music-retag` are wrappers that exec a store copy of
  `modules/music/scripts/`, so `music-common.sh` sits beside `music-retag.sh`
  and both work inside `freebuff-box` without sharing `~/.scripts`.

## Commands

```bash
music-fetch 'https://music.youtube.com/watch?v=...'  # or a search phrase
music-fetch -n URL                # download only, leave it in staging
music-retag -n                    # list items with no MusicBrainz ID
music-retag -n 'artist:...'       # list what a query would match
music-retag                       # clean the tags and re-match by fingerprint
music-retag 'path::.*'            # every item, after changing the cleaners
beet ls -f '$artist - $title' 'mb_trackid::^$'
beet mbsync                       # fill in the IDs a scrobble needs
systemctl --user status mpd listenbrainz-mpd mpdscribble blissify-analyze.timer
```

`music-retag` does not re-import library items: beets' `beet import -L -s`
deletes the row and re-adds the item with a new ID, and its loose matching
accepted a wrong remix match in the 2026-12-19 run. It cleans the junk tags,
backs up the database to `library.db.pre-music-retag.bak`, applies only 0.95+
AcoustID fingerprint matches whose recording title matches, and runs
`beet mbsync -M` on targeted items with an ID. Failed AcoustID lookup and
update IDs are printed for a rerun; the post-clean pass and final count still
run. Both scripts check `beet ls` failures instead of treating an invalid query
as an empty result. `music-fetch` downloads into a per-run directory under
staging, imports only that directory, snapshots the item IDs, and runs
`beet mbsync` only on the new IDs; `music-retag` syncs only the items it
targeted. Both pass `-M`, so a sync never moves files.
`blissify-sync.sh` initializes when `config.json` or `songs.db` is missing and
otherwise updates. The installed `blissify` is a wrapper that exports the
`MPD_HOST=127.0.0.1` and `MPD_PORT=6600` defaults for the timer, the rmpc
keybind, shells and `music-fetch`; upstream still reads those variables and
warns when they are unset. `music-fetch` runs `blissify update` only when
`~/.config/bliss-rs/config.json` and `songs.db` exist, so it skips cleanly
inside the sandbox (that directory is not shared) and the host timer analyzes
the new files. The analysis unit runs at Nice 19 with idle I/O so a scan does
not compete with games or interactive work.

## From the agent sandbox

Bare `freebuff` hides `$HOME`, so the library and config must be opted in for
one launch:

```bash
FREEBUFF_BOX_SHARE="$HOME/Music $HOME/.local/share/beets $HOME/.config/beets" freebuff
```

All three paths are needed: the audio, the beets database, and the config plus
the AcoustID key. The wrappers pick up their store copies on their own, so
`~/.scripts` is not shared. An entry equal to or containing `$HOME` is refused
by the wrapper; name the specific directories.

In nushell, `freebuff-music` (defined in `modules/core/shell.nix`) sets the
same list for one launch.

## Operational lessons

- **Do not pipe a modifying beets command.** `beet modify … | head` loses the
  write: `head` exits, `beet` gets SIGPIPE and the update never lands. Capture
  to a variable or redirect to a file instead.
- **MusicBrainz phrase queries miss `・`-split names.** Search the parts
  separately ("A・B" as "A" and "B") rather than the joined string.
- **`beet modify mb_artistid` does not write the file tag.** It updates the
  beets database only. Use mutagen (or a normal import) when the file itself
  has to carry the ID.
- **AcoustID fingerprints are not proof below 0.95.** A cover reusing an
  instrumental can score ~0.74 against the original; `music-retag` writes the
  artist only from a 0.95+ result.
- **Rate-limit and checkpoint.** AcoustID/MusicBrainz runs are long and remote
  errors are normal: sleep between requests, keep a checkpoint, and rerun; the
  script counts what is still missing instead of failing the whole run.
- **Retag needs the file tags, not just the DB.** Run `music-retag -n` first to
  see the scope, and `music-retag 'path::.*'` after changing the cleaners.
- **Do not re-import library items to retag them.** `beet import -L -s`
  deletes the item row and re-adds it with a new ID, and its loose matching
  accepted a wrong remix match. `music-retag` uses `beet modify` and leaves
  `library.db.pre-music-retag.bak` as the rollback copy.
- **`beet import` moves files.** `import.move` is on, so a failed import can
  leave files in staging; check `~/Downloads/ytmusic` before re-running.
- **A seek back to the start is a new listen.** `listenbrainz-mpd` 2.6.1
  treats a restart after a pause or while playing as a resume and drops the
  second play; the flake patches it with mpdscribble's repeated-song heuristic.
  If the patch is removed, Last.fm will count the restart and ListenBrainz
  will not.
- **blissify 0.6.2 still connects through `MPD_HOST`/`MPD_PORT`.** Its new
  `tuned` distance metric is selected with `blissify playlist --distance tuned
  30`; the rmpc `S` keybind keeps the default euclidean distance.

## After a change

`./scripts/test-scripts.sh` covers the tag cleaners and stub-driven flows for
`music-fetch`, `music-retag` and `blissify-sync.sh` without beets. Then
`./scripts/check.sh --strict`; a live library operation (retag, scrobble) is
host-only and should be reported as unverified if it did not run.
