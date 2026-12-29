# Gaming notes

Background moved out of `modules/gaming/*.nix` and the old home-manager
profile files. `base.nix` is the shared Proton/game runtime; `steam.nix` and
`games.nix` both import it and attach their user settings through
`home-manager.users.${config.primaryUser}`.

## Steam (`modules/gaming/steam.nix`)

- Steam comes from nixpkgs, overridden to load SLSsteam through
  `extraEnv.LD_AUDIT = "${slsSteam}/SLSsteam.so"`. SLSsteam hooks the Steam
  client.
- SLSsteam is the `sls-steam` flake input. It compiles locally, so it opts in to
  `localBuild` (mold flag unused: its Makefile hardcodes `g++` and linker flags).
  A local patch (`sls-steam-no-notifications.patch`) makes its logger skip
  desktop notifications so SLSsteam and its Lua plugins stay quiet without
  touching the `config.yaml` ASSella manages.
- Steam runs inside an FHS that only includes packages from its own closure, so
  Chromium cannot find the Catppuccin cursor theme from the home profile
  (nixpkgs#437281). The module appends `config.stylix.cursor.package` to
  `extraPackages` so it is under `/share/icons` there; `lib.mkAfter` keeps the
  module's font packages in the list.
- User side (`home-manager.users.${config.primaryUser}`):
  - `~/.local/share/SLSsteam/SLSsteam.so` links to the same notification-patched
    store binary. ASSella does not read Steam's `LD_AUDIT`; it only detects
    SLSsteam at that path and treats a path under `/nix/store` as Nix-managed
    instead of offering the Headcrab installer (unsupported on NixOS).
  - `steamnetsock-patch` (built from a pinned source revision: `yesyes0649`,
    rev `debc68203bee5bad0f8740a7aefa0e988b951d8d`, update rev and hash
    together) is installed on every switch at
    `~/.config/SLSsteam/tools/netsock/netsock.so`, where ASSella's Netsock
    launch option loads it. Headcrab's installer downloads the same file, and
    ASSella's own copy was missing, leaving the launch line pointing at
    nothing; this profile replaces Headcrab.
  - No declarative ACCELA config (ASSella manages its own settings).
  - Activation makes the old read-only ACCELA `steam_headers.db` writable
    (legacy root path and `~/.local/share/ACCELA/db/steam_headers.db`, and the
    `db/` directory). The old ACCELA AppImage shipped it 0444, and both ACCELA
    and ASSella copy or move it with `copy2`/`move`, keeping that mode; every
    cache write then failed with "attempt to write a readonly database".

## Launchers and tools

The non-Steam launchers (Prism, Heroic, faugus-launcher, Quadra, both Nightcap
clients, Roblox Launcher and osu!lazer) live in `modules/gaming/games.nix`;
ASSella is in `steam.nix`.

- ASSella, the maintained fork of ACCELA, has no flake or nixpkgs package:
  fetch its pinned release AppImage and wrap it in an FHS like the old
  enter-the-wired ACCELA package. The AppImage carries its own Python/Qt
  runtime; `xcb-util-cursor` and `zstd` are the libraries Qt needs from outside.
  It downloads Steam depots and registers the games in the Steam library
  through SLSsteam (restart Steam after an install); faugus-launcher stays for
  non-Steam games. It needs a Hubcap API key or manifest ZIPs.
- Heroic, Prism and faugus-launcher cover non-Steam games. No Wine or
  winetricks: Proton (through Steam, Heroic and faugus-launcher) is the only way
  Windows games run here; re-add both if a plain Wine prefix is ever needed.
- Quadra compiles locally, so it uses `localBuild`.
- Both Nightcap editions: the Mac client keeps state under `~/.config/nightcap`
  and `~/.local/share/nightcap`; the Android one (binary `mocktail`) uses
  `~/.config/mocktail` and `~/.local/share/mocktail`, so they coexist.
- Roblox Launcher: `modules/gaming/roblox-launcher/` is a native GTK4/libadwaita
  app (Python: `roblox_launcher.py` is the window, `roblox_api.py` holds the
  Roblox endpoints and the cookie file; `package.nix` installs both, and
  `games.nix` adds it to the user profile with a `Roblox Launcher` desktop
  entry). The sidebar has Charts (the public game charts: Top Trending,
  Up-and-Coming, Top Playing Now, Fun with Friends, Top Revisited),
  Recommended, Favorites, Continue Playing, Friends, Messages and Recent
  Servers; the header has search, Back/Forward, refresh and a
  keyboard-shortcuts button. Signed out, Charts and Recent Servers stay
  visible (Recent Servers can rejoin a stored server but needs sign-in to
  check if it is running), and the Sign in button is shown: Recommended,
  Favorites, Continue Playing, Friends and Messages stay hidden until
  sign-in. Clicking a tile opens a game page with a banner,
  title, creator, visits, playing count, rating, favorites, player limit,
  genre and three tabs: Overview (About description with Read More and
  screenshots), Servers and Badges. A signed-in user also sees a Favorite
  button on the game page. The Play button runs
  `nightcap roblox://experiences/start?placeId=<placeId>`, the same
  `roblox://experiences/start` link that the website's Play button hands the
  client, so the game starts in Nightcap without a browser. The launcher
  command comes from `ROBLOX_LAUNCHER` (default `nightcap`); on Windows the
  app calls `os.startfile(uri)` instead. Server and friend Join buttons add
  `gameInstanceId=<jobId>`, and private-server Join buttons add
  `accessCode=<code>`. Profiles open inside the main window and share a
  Back/Forward history with game and search pages, so the launcher keeps the
  loaded page state and the user does not have to reopen views; the keyboard
  shortcuts cover the same navigation and common actions.
  - Sign-in is cookie-based because Roblox offers no outside-app login. The
    sidebar Sign in dialog asks for the `.ROBLOSECURITY` cookie value copied
    from roblox.com in the browser (developer tools, Application → Cookies →
    https://www.roblox.com). It is checked with
    `users.roblox.com/v1/users/authenticated` and saved to
    `~/.config/roblox-launcher/session.json` (directory 0700, file 0600) without
    logging; the app sends it only to Roblox hosts over HTTPS. The cookie is as
    powerful as the password and gives full account access, and third-party
    clients are outside Roblox's terms. Sign Out deletes the file and leaves
    the browser session signed in (no server-side logout). A cookie Roblox
    rejects (HTTP 401) clears the file and shows the sign-in hint again.
  - Charts use `explore-api/v1/get-sort-content` (up to 100 games per sort;
    the reply has no pagination token). Recommended shows the `topicId`
    100000000 ("Recommended for you") row of
    `POST apis.roblox.com/discovery-api/omni-recommendation` with
    `{"pageType":"Home","sessionId":<uuid>}`. Continue Playing is the
    `topicId` 100000003 row from the same request. Game names and player
    counts come from the reply's `contentMetadata.Game` block, with
    `games/v1/games` as the fallback for missing entries. Both Home rows keep
    up to 100 games from the reply; the reply has no pagination token. Both
    use the sign-in cookie, so they return HTTP 401 when signed out.
  - Game grids use `Gtk.GridView` with a `Gio.ListStore`. Each tile keeps a
    fixed 240 px width with a centered 224×126 (16:9) thumbnail, so wider
    windows do not stretch the cards. The number of columns follows the grid
    width (from 1 up to 12), checked while the grid is visible, so a wider
    window shows more games per row instead of leaving large gaps; the default
    1120 px window shows 3 columns and an 1800 px window shows 6. A chart,
    search, Recommended, Favorites or Continue page shows 24 games first and
    a "Showing N of M" / Load More row; Load More appends the next 24 games.
    GTK 4.24 keeps a large internal `GridView` tile pool (about 193 tiles in
    a test), so without the page limit a 100-game chart creates all 100 tiles
    and loads all their thumbnails; the 24-tile page bounds the initial
    tiles and decoded images, and the user chooses to load more. A hidden
    game page drops its decoded thumbnail textures and reloads them from the
    disk cache when it is shown again. All network calls and image decoding
    run in worker threads and return to the UI through `GLib.idle_add`; the
    main loop only assigns the finished `Gdk.Texture` to a `Gtk.Picture`.
  - Favorites come from `games.roblox.com/v2/users/<id>/favorite/games` (newest
    first, up to 100 games; player counts from `games/v1/games`). The game
    page's Favorite button reads and changes the state through
    `GET`/`POST games.roblox.com/v1/games/<universeId>/favorites`
    (`{"isFavorited": true|false}`; the POST returns an empty API model), and
    clears the favorites cache on success. The header search covers games and
    people: results have Games and People tabs, and on Friends or Messages the
    People tab is selected by default. The People tab lists matching local
    friends first (each with a Message button), then accounts from
    `users.roblox.com/v1/users/search`; that endpoint allows one unauthenticated
    request per minute, so an HTTP 429 reply shows a wait message and Retry,
    and a signed-in request sends the session cookie. A player row opens its
    profile. Friends use
    `friends.roblox.com/v1/users/<id>/friends/find` (cursor pages) and the older
    `friends.roblox.com/v1/users/<id>/friends` (ids only, up to 300): the app
    merges both lists, removes duplicates and drops invalid ids, and uses one
    list if the other request fails. Names come in bulk from
    `POST users.roblox.com/v1/users`; status comes from
    `POST presence.roblox.com/v1/presence/users` (50 ids per request; the CSRF
    token is read from the 403 reply and retried). A presence or profile
    insights failure does not hide the list, and a card that cannot be built is
    skipped so the other friends still show. Cards flow up to 3 per row (2 at
    the default window width, fewer when the window is narrow), sorted in-game
    first, then online, Studio, offline; a friend in a game has a Join button
    with a play icon that runs
    `roblox://experiences/start?placeId=<placeId>&gameInstanceId=<jobId>`, a
    message button that opens the chat with that friend, and the avatar/name
    opens that player's profile (the card text is capped so long names cannot
    break the grid). The Friends page header shows a summary line and four
    filter cards with counts (All, In game, Online, Offline; click one to
    filter the cards) plus a Sort by menu (Status, Name A–Z, Last seen).
    Cards use 48 px avatars with presence dots and a colored status line.
    They show "Friends since <date>" when profile insights provide it,
    "N mutual friends" from the same friends' insights endpoint when Roblox
    returns mutual counts, and "Last seen <time>" for offline friends from
    presence `lastOnline`; each is omitted when Roblox does not return it.
    The profile opens as a page inside the main window, not a separate window.
    It shows the avatar, display name, username, Verified/Premium/Admin/banned
    marks, join date and account age, live presence (Playing <game> with a
    Join button, Online, In Studio or Last seen) and friends/followers/following
    counts from `users.roblox.com/v1/users/<id>`,
    `POST apis.roblox.com/profile-platform-api/v1/profiles/get`
    (`UserProfileHeader`; count endpoints as a fallback) and
    `thumbnails.roblox.com/v1/users/avatar`. Signed-in viewers also get
    Friends since, Mutual friends, Age verification and Friended from data
    `POST apis.roblox.com/profile-insights-api/v1/multiProfileInsights`
    (friendship data only works for your friends), plus a Message button for
    friends. Currently Wearing comes from
    `avatar.roblox.com/v1/users/<id>/avatar` (names grouped as type: item),
    Saved Outfits (up to 8) comes from
    `avatar.roblox.com/v1/users/<id>/outfits` with thumbnails from
    `thumbnails.roblox.com/v1/users/outfits`, up to 6 Favorite Games from
    `games.roblox.com/v2/users/<id>/favorite/games`
    (a click opens the game page), and the first 10 Groups with role and member
    count from `groups.roblox.com/v2/users/<id>/groups/roles`. Those optional
    sections are skipped if their request fails. A description appears only if
    Roblox returns one (it usually does not). The profile needs no sign-in and
    opens from a friend card (avatar or name), a friend in a game or a
    one-to-one message thread. Recommended, Favorites, Continue Playing,
    Friends and Messages are hidden until sign-in. The account box shows
    avatar, display name, username and Robux
    (`economy.roblox.com/v1/users/<id>/currency`).
  - Navigation and keyboard: the header keeps Back/Forward history for game,
    profile and search pages (returning to a game page keeps its loaded tab,
    servers and scroll position, and does not spend another server-list
    request), and Messages threads/pickers use the same Back button. Keys:
    Alt+Left, Backspace or Escape go back; Alt+Right goes forward; Alt+1 to
    Alt+7 open Charts, Recommended, Favorites, Continue Playing, Friends,
    Messages and Recent Servers; Ctrl+F or Ctrl+K focuses search; Ctrl+R or F5
    refreshes; F1 or the keyboard button shows this list. Escape or Backspace
    also closes a message thread or friend picker. Search, message and other
    text fields (including `Gtk.SearchEntry`) keep normal Backspace editing;
    Backspace only goes back when no editable text field has focus.
  - Messages use `apis.roblox.com/platform-chat-api/v1`
    (`get-user-conversations`, `get-conversation-messages`, `send-messages` and
    `create-conversations` with type `one_to_one`); the older `chat.roblox.com`
    API answers HTTP 503. The Messages page lists conversations with avatar,
    preview, unread count and time (New Message, Refresh, Load More
    Conversations), opens a thread with message bubbles, Load Older Messages
    and a compose field (Enter sends; 500 character limit), and New Message
    opens a friend picker that starts or reuses a one-to-one conversation. An
    empty message with no moderation flag shows "Message unavailable" (a
    deleted message shows "Message deleted"), so the app does not guess that
    an unmarked empty message was filtered. A message is marked filtered only
    when Roblox explicitly says so in `moderation_type`/`moderationType`,
    `resultType`/`result_type` or `status` (for example `moderated`; values
    such as `trusted_comms`, `not_moderated` or `unmoderated` are not treated
    as moderated), and only then shows "Message filtered by Roblox". Content
    comes from `content`, a content object, or `content_to_display` /
    `contentToDisplay`. On send, only an explicit moderation flag shows
    "Roblox filtered that message"; if the send reply has no message the app
    shows a generic send error, and if the reply omits the message text without
    a moderation flag the app shows the sent text instead of calling it
    filtered. Roblox's Friends chat had false-moderation reports in November
    2026; the app now relies only on explicit flags, but filtering on Roblox's
    side can still happen. Opening a thread from the list, a friend's Message
    button or New
    Message moves keyboard focus to the compose field, so typing starts right
    away. There is no polling and no mark-as-read: refresh or reopen the tab
    to see new messages, and unread counts come from the list reply. Messages
    need sign-in; an HTTP 401 reply clears the cookie like other signed-in
    views.
  - Recent Servers (visible signed out, Alt+7) keeps the last 20 servers
    joined from this launcher in
    `~/.config/roblox-launcher/recent_servers.json` (directory 0700, file
    0600), newest first. A server join (from Servers, private servers, a
    friend's Join button, Quick Play or a recent row) records place id, server
    id, optional access code, time and any known name, creator, universe and
    region; a place-only Play does not record. Rows show a thumbnail, game name
    (resolved from `apis.roblox.com/universes/v1/places/<placeId>/universe`
    and `games/v1/games` when the entry has no name), last joined time, a short
    server id (full id in the tooltip), status and Rejoin. Signed in, each row
    is checked with `POST gamejoin.roblox.com/v1/join-game-instance`
    (`{placeId, gameId, gameJoinAttemptId, isTeleport:false}`, headers
    `User-Agent: Roblox/WinInet`, `Origin: https://roblox.com`,
    `Referer: https://www.roblox.com/games/<placeId>/`, with CSRF retry). A
    reply with `joinScript` or status 2, 6 or 22 means the server is running;
    HTTP 400/404, status 5 or a not-found message means it has closed; other
    replies and errors are unknown. The status line shows "Server is
    running" (Rejoin), "Server has closed" (Play Again launches the place
    without a server id so Roblox starts a new server), "Could not check if
    this server is running" (Rejoin still tries the server), "Sign in to
    check if this server is running" (signed out; Rejoin works), or a checking
    line while the request runs. Check Again reloads the list and checks
    again; Clear asks for confirmation before deleting the file. Rejoin uses
    the same `gameInstanceId` link (and `accessCode` when saved) and updates
    the entry's time; Play Again uses the place-only link. The check is
    best-effort because Roblox's join API is undocumented and may change, and
    Roblox may start another server if Rejoin uses an id that has closed.
  - The game page Servers tab comes from
    `games.roblox.com/v1/games/<placeId>/servers/Public` (`sortOrder=Desc`,
    `limit=100`, `excludeFullGames=false`, cursor paging for Load More
    Servers). Roblox allows only 3 requests per IP per 60 s for this endpoint
    (`x-ratelimit-limit: 3;w=60`), so the app keeps a local 3-per-minute window
    and shows "Roblox rate-limited the server list. Wait N s..." instead of
    sending another request; an HTTP 429 reply updates the wait from
    `Retry-After`/`x-ratelimit-reset`. A failed refresh keeps the loaded rows
    and offers Try Again. Show full servers filters the fetched list locally
    (full servers are marked Full and get a Join Queue button that opens the
    `gameInstanceId` link so Roblox queues the player); toggling it does not
    make a request. The Players menu filters locally (any players, at least 1
    player, or at least 25/50/75% full) and the Version menu filters to the
    newest loaded place version; neither makes a request. A star button next
    to the menus saves or clears the selected Region as the preferred region
    for Quick Play in `~/.config/roblox-launcher/settings.json` (directory
    0700, file 0600). The Sort by menu sorts the loaded list by Default, Ping
    low to high, Ping high to low, Players high to low, Players low to high,
    Uptime longest first or Region A to Z. The Region menu filters the loaded
    list by the country/city labels that locations provide and does not make a
    request. Load All Servers adds pages of 100 up to 200 servers and stops on
    an error or rate limit. Roblox does not publish queue length: the client
    shows the player's own place in the queue after joining, and the join
    API's `queuePosition` is not used. Each row shows players/max players, ping
    and FPS, a flag with city or country when known (e.g. `🇺🇸 Miami`), server
    uptime (from `first_seen`) and place version (`v<place_version>`) when
    RoValRa returns them, and a copy button that copies the server id and
    shows a toast. Roblox's server list has no location field, so location,
    uptime and version come from RoValra's public API
    (`apis.rovalra.com/v1/servers/details`, up to 50 server ids per request,
    no sign-in); the data is crowdsourced, may be missing for a server, and a
    failed lookup is ignored without hiding the row. A server where a
    signed-in friend plays (presence `gameId` matches the server id) shows
    "Friends: name". The Friends in this game section groups friends by
    server (`gameId`): each group shows the server's players/max players,
    location, uptime, version, Full tag and a Join or Join Queue button, with
    a Profile button per friend; a server group not in the loaded list says so
    instead of guessing. The Quick Play button on the game page joins the open
    server with the lowest ping in the saved preferred region when one exists
    (more players breaks a tie), otherwise the lowest-ping open server in any
    region; the toast names the region or says another region was used. The
    Places tab lists places of the universe from
    `develop.roblox.com/v1/universes/<universeId>/places` (up to 100), marks
    the main place and subplaces, and gives each a Play button that launches
    its place id. Public servers do not need sign-in.
  - Private servers use `games.roblox.com/v1/games/<placeId>/private-servers`
    (signed in only, cursor paging with Load More Private Servers). They list
    the servers you own or can join with name, owner, players, ping and FPS;
    Join adds `accessCode` when Roblox returns one. Signed-out users do not see
    the section, and an HTTP 401 reply clears the cookie and asks to sign in
    again. A 400/403/404 reply shows "Private servers are not available for
    this game".
  - Badges come from `badges.roblox.com/v1/universes/<universeId>/badges` (up
    to 50 by awarded count) in a grid of up to 6 per row, with icons from
    `thumbnails/v1/assets`. The server, private-server and badge sections load
    after the game details and show Try Again when a request fails.
  - Charts, search, the game page (metadata, votes from
    `games/v1/games/votes`, favorite count, media from
    `games/v2/games/<universeId>/media` via `thumbnails/v1/assets`), servers,
    badges, headshots (`thumbnails/v1/users/avatar-headshot`) and thumbnails
    work without sign-in. Images are cached under
    `~/.cache/roblox-launcher/thumbs` and decoded from their bytes with
    `Gdk.Texture.new_from_bytes` in a worker thread. The endpoints are
    undocumented and can change; a failed request shows an error page with a
    Try Again button. Not
    shown: friend requests, group chat creation, message polling or
    mark-as-read, joining a friend who is only online, and recent servers
    joined outside this launcher. Undo: drop
    `robloxLauncher` and `home.packages` in `games.nix`, the
    `modules/gaming/roblox-launcher/` directory,
    `~/.config/roblox-launcher/session.json`,
    `~/.config/roblox-launcher/settings.json` and
    `~/.config/roblox-launcher/recent_servers.json`.
  - Windows and other platforms: the app is Python 3 with PyGObject (GTK4 and
    libadwaita), so a Windows build needs Python 3, PyGObject and the GTK4 /
    libadwaita runtime (for example MSYS2 `mingw-w64-*-python-gobject` with
    `gtk4` and `libadwaita`, or equivalent wheels), and the Roblox Player
    installed as the `roblox://` handler (the app calls `os.startfile` on
    Windows). Windows has no XDG directories: the code falls back to
    `~/.config/roblox-launcher` and `~/.cache/roblox-launcher`, so a Windows
    build should use `%APPDATA%` and `%LOCALAPPDATA%` and protect the cookie
    with a user-only ACL or Windows DPAPI, because `chmod 0600` does not
    restrict access there. Package it with PyInstaller or an MSYS2 environment
    and add a Start menu shortcut, because the `.desktop` entry is Linux-only.
    On macOS the XDG directories fall back to `~/.config` and `~/.cache`; set
    `ROBLOX_LAUNCHER` if the Mac client is not named `nightcap`. Only the
    Linux build in this repository is built and tested; the Windows and macOS
    paths are untested.
- Both clients show their sign-in and browser windows through a short-lived
  WebKitGTK helper (`nightcap_webview_helper` / `mocktail_webview_helper`).
  Destroying a GTK4 web view leaves its web process running (WebKit bug 333249;
  the fix is not in a release yet), and WebKit child processes quit only when
  they notice the helper exited. `games.nix` replaces `bin/nightcap` and
  `bin/mocktail` with wrappers that point `NIGHTCAP_WEBVIEW_HELPER` /
  `MOCKTAIL_WEBVIEW_HELPER` at a wrapper around the real helper; it marks the
  helper's environment and, when the helper exits, kills any leftover process
  with that marker. The wrapper kills with SIGKILL after the helper is gone
  (safe: the UI process has exited) and does not patch either app. Undo: drop
  `nightcapApp`/`mocktailApp` in `games.nix` and install the two packages
  directly.
- osu!lazer is `osu-lazer-bin`, the release AppImage: the source build has no
  score submission or multiplayer.
- `hardware.graphics.enable32Bit = true` for 32-bit game libraries.

## Proton and kernel (`modules/gaming/base.nix`)

The shared gaming base is imported by both `steam.nix` and `games.nix`:

- Proton-CachyOS (chaotic input; `x86_64_v3` build when the CPU has AVX2, the
  generic build is the fallback so the profile evaluates on older CPUs) and
  Proton-GE (nixpkgs) are linked into
  `~/.local/share/Steam/compatibilitytools.d/`. None of Steam,
  faugus-launcher or Heroic can be pointed at an existing Proton tree, so one
  shared copy is linked instead of each launcher downloading its own.
- 32-bit graphics (`hardware.graphics.enable32Bit`) are enabled here.
- `PROTON_ENABLE_WAYLAND = "1"` in the session: Proton-CachyOS and Proton-GE
  use Wine's Wayland driver; XWayland stays enabled for X11-only apps. A launch
  can override with `PROTON_ENABLE_WAYLAND=0`.
- Proton 11 uses NTSync when `/dev/ntsync` exists and falls back to
  FSync/ESync. The CachyOS kernel builds it as a module (`CONFIG_NTSYNC=m`)
  with no autoload alias, so `boot.kernelModules = ["ntsync"]` loads it at
  boot. A launch can opt out with `PROTON_NO_NTSYNC=1`.

## GameMode (`modules/gaming/base.nix`)

`renice = 10` and `desiredgov = "performance"` raise the game above the desktop
and pin the CPU to the performance governor (the previous governor is restored
afterwards). The GPU section is not set: its NVIDIA options need an X11 display
with Coolbits, which Wayland does not provide, and the card boosts on its own
during a game.

## Gamescope

- No `capSysNice`: its security wrapper cannot gain the file capability inside
  Nightcap's bubblewrap FHS, so gamescope dies at once. GameMode already raises
  the game's priority.
- `enableWsi = true` adds `gamescope-wsi` (32- and 64-bit) to the Vulkan layer
  stack so Vulkan games present directly to gamescope. On NVIDIA it needs the
  explicit-sync patch below; without it, upscaling with WSI crashes gamescope.
- Default 1080p internal image integer-scaled to the 4K panel in fullscreen
  (`-w 1920 -h 1080 -W 3840 -H 2160 -S integer -f`). A launch can override size
  or scale flags, but `-f` stays on.
- `gamescope-cursor-scale.patch` is a backport of upstream PR #2638
  (proportional cursor scaling and resize at upload; open, not merged).
  gamescope 3.17.3 floors the `--cursor-scale-height` ratio and never shrinks
  a nested cursor, so a small bitmap cursor kept its own pixel size whatever
  the flag said. Nightcap's Roblox cursor is 64×64 with the arrow only 17×24
  px inside it, so it stayed tiny. The backport scales 1x client bitmaps (64
  px and under) by `output height / cursor-scale-height` relative to their own
  size, and themed cursors to the 36 px base times that ratio. On this
  3840×2160 screen at scale 1.5, `--cursor-scale-height 1440` gives 1.5×: the
  Roblox cursor becomes 96 px (arrow about 26×36 px), and Nightcap's SDL theme
  cursor (the 32 px image, same as the desktop cursor's) becomes 48 px (arrow
  about 29×38 px). `1080` gives 2× (128 px and 64 px), `1620` gives 1.33×
  (85 px and 43 px). The flag only has this effect when gamescope draws the
  cursor itself (for example with `--force-grab-cursor`), and gamescope sets
  `XCURSOR_SIZE` to 256 for the game while it is set. The patched package
  compiles locally on switch; drop the patch when PR #2638 is in a release.
- `gamescope-mouse-speed.patch` is a backport of upstream PR #2442 (open, not
  merged; "match desktop mouse speed in relative mode"). With
  `--force-grab-cursor`, gamescope 3.17.3 moves its cursor by the raw mouse
  delta inside the 1920×1080 image, so on this 4K screen at scale 1.5 the
  cursor moves 4/3 as fast as the desktop pointer (upstream issue #196). The
  backport makes the visible cursor use the host's accelerated movement and
  output scale, and scales it to the focused window, so it moves at desktop
  speed. Camera look (shift lock, right-click drag) keeps the raw relative
  movement, so Roblox sensitivity does not change.
  `--ignore-mouse-acceleration` restores the old behaviour. Drop the patch
  when PR #2442 is in a release.
- `gamescope-explicit-sync.patch` is a backport of upstream PR #1841 (open,
  not merged; "Refactor timeline synchronization") to gamescope 3.17.3.
  Gamescope imports DRM syncobj file descriptors as Vulkan timeline
  semaphores with `VK_EXTERNAL_SEMAPHORE_HANDLE_TYPE_OPAQUE_FD_BIT`. That works
  on Mesa, but the NVIDIA driver rejects the import: `SyncobjFdToHandle failed`
  and `vkImportSemaphoreFdKHR failed (VkResult: -3)` in the journal, then a
  SIGSEGV in `CVulkanDevice::submitInternal`. It happens in nested Wayland
  with upscaling (for example FSR) when a Vulkan game uses the Gamescope WSI
  layer. The backport uses DRM sync files and binary Vulkan semaphores
  (`VK_EXTERNAL_SEMAPHORE_HANDLE_TYPE_SYNC_FD_BIT`) instead, so the import
  works on NVIDIA. This replaces the old workaround `ENABLE_GAMESCOPE_WSI=0`
  in launch options; WSI can stay on. Drop the patch when PR #1841 is in a
  release.
- `gamescope-keyboard-repeat.patch` is a backport of upstream PR #2526 (open,
  not merged). Gamescope 3.17.3 ignores the host's keyboard repeat settings
  and hardcodes 25 keys per second after a 600 ms delay for its Wayland
  clients (upstream issue #2510). Hyprland sends its own settings: 40 keys
  per second after 250 ms here. The backport makes the nested Wayland backend
  forward the host's repeat settings to both keyboards, so held keys repeat
  like on the desktop, and adds `--keyboard-repeat-rate` and
  `--keyboard-repeat-delay` flags to override them. Drop the patch when
  PR #2526 is in a release.

## Autoclicker (`modules/gaming/autoclicker.nix`)

`theclicker` (packaged in `modules/gaming/autoclicker.nix`, toggled by
`modules/gaming/scripts/theclicker-toggle.sh`, linked as
`~/.scripts/theclicker-toggle.sh`) reads the mouse and writes `/dev/uinput`, so
the user needs uaccess on both. `hardware.uinput.enable = true` and a udev rule
numbered `70-uinput-uaccess.rules` (below 73, when systemd applies uaccess);
the mouse-specific half lives in `hosts/nixos/peripherals.nix`.

## Amethyst Mod Manager (`modules/gaming/amethyst.nix`)

Linux-native mod manager from nixpkgs. Declaring the NXM handler here keeps
Nexus "Mod Manager Download" links working after a switch instead of depending
on the handler files Amethyst writes into home. The desktop file name and
contents match what Amethyst's `nxm_handler.py` writes, so its startup check
leaves the managed copy in place. Settings live in
`~/.config/AmethystModManager`; mods default to `~/Games/Amethyst`.

## Fleasion (`modules/gaming/fleasion.nix`)

- No nixpkgs package and no upstream flake: `fleasion.nix` fetches the pinned
  Linux release file (a PyInstaller one-file bundle, GPL-3.0) by version and
  hash. Update it by changing those two values.
- The bundle carries Python, PySide6/Qt and most xcb libs, but loads GL, EGL,
  fontconfig, PortAudio, wayland and three xcb libs from the host. Those are
  added to `programs.nix-ld.libraries`: the app's own desktop launcher and its
  restarts run the store binary directly, so a wrapper's `LD_LIBRARY_PATH`
  would be skipped.
- Installed in the user profile (`home.packages`); settings, presets and logs
  live in `~/.config/Fleasion`.
- Default Env Proxy mode leaves `/etc/hosts` alone. Hosts File mode cannot
  write the generated `/etc/hosts`, and the app shows the declarative NixOS
  guidance instead; the privileged helper it installs with `pkexec` lives
  outside the store and is not managed here.
- The host keeps Yama `kernel.yama.ptrace_scope = 1`. Fleasion reads the
  Roblox Player's memory for TLS keys and warns when that is blocked; launch
  Roblox through Fleasion, or set the sysctl (it lowers process isolation).
