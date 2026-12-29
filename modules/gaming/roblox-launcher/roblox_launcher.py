#!/usr/bin/env python3
# Roblox Launcher: native Roblox browser that signs in with the browser cookie
# and starts games and friends in Nightcap.
# Background: docs/gaming.md

import os
import queue
import subprocess
import sys
import threading
import time
import traceback
import urllib.parse
from datetime import datetime, timezone

import gi

gi.require_version("Gtk", "4.0")
gi.require_version("Adw", "1")

from gi.repository import Adw, Gdk, Gio, GLib, GObject, Gtk, Pango

import roblox_api as api

SORT_ICONS = {
    "top-trending": "go-up-symbolic",
    "up-and-coming": "value-increase-symbolic",
    "top-playing-now": "media-playback-start-symbolic",
    "fun-with-friends": "emoji-people-symbolic",
    "top-revisited": "document-open-recent-symbolic",
}
DEFAULT_SORT_ICON = "view-grid-symbolic"
NAV_ITEMS = [
    ("charts", "Charts", "view-grid-symbolic"),
    ("recommended", "Recommended", "star-new-symbolic"),
    ("favorites", "Favorites", "starred-symbolic"),
    ("continue", "Continue Playing", "document-open-recent-symbolic"),
    ("friends", "Friends", "emoji-people-symbolic"),
    ("messages", "Messages", "mail-unread-symbolic"),
    ("recent", "Recent Servers", "network-server-symbolic"),
]
SIGNED_IN_SECTIONS = ("recommended", "favorites", "continue", "friends", "messages")
GAME_PAGE_SIZE = 24
GAME_TILE_WIDTH = 240
GAME_THUMB_WIDTH = 224
GAME_THUMB_HEIGHT = 126
GAME_MAX_COLUMNS = 12

CSS = """
.thumb-frame {
  border-radius: 10px;
  background-color: rgba(128, 128, 128, 0.16);
}
.banner-frame {
  border-radius: 12px;
  background-color: rgba(128, 128, 128, 0.16);
}
.screenshot-frame {
  border-radius: 8px;
  background-color: rgba(128, 128, 128, 0.16);
}
.friend-name {
  font-weight: 600;
}
.profile-avatar {
  border-radius: 16px;
  background-color: rgba(128, 128, 128, 0.16);
}
.friend-profile {
  padding: 0;
  min-height: 0;
}
.row-title {
  font-weight: 600;
}
.badge-frame {
  border-radius: 10px;
  background-color: rgba(128, 128, 128, 0.16);
}
.message-bubble {
  border-radius: 12px;
  padding: 8px 12px;
}
.message-other {
  background-color: rgba(128, 128, 128, 0.16);
}
.message-own {
  background-color: alpha(@accent_bg_color, 0.22);
}
.message-meta {
  font-size: 0.8em;
}
.unread-pill {
  background-color: @accent_bg_color;
  color: @accent_fg_color;
  border-radius: 999px;
  padding: 1px 8px;
  font-size: 0.8em;
}
.chip {
  border-radius: 999px;
  background-color: rgba(128, 128, 128, 0.16);
  padding: 4px 10px;
}
.friend-filter {
  padding: 8px 10px;
  border-radius: 12px;
  border: 1px solid transparent;
  background-color: rgba(128, 128, 128, 0.12);
}
.friend-filter:hover {
  background-color: rgba(128, 128, 128, 0.18);
}
.friend-filter:checked {
  background-color: alpha(@accent_bg_color, 0.20);
  border-color: alpha(@accent_bg_color, 0.55);
}
.friend-filter:checked:hover {
  background-color: alpha(@accent_bg_color, 0.26);
}
.friend-stat-count {
  font-size: 1.15em;
  font-weight: 700;
}
.friend-dot {
  border-radius: 999px;
  min-width: 9px;
  min-height: 9px;
  background-color: rgba(128, 128, 128, 0.55);
}
.friend-dot-online {
  background-color: #2ec27e;
}
.game-tile {
  padding: 4px;
  border-radius: 12px;
}
.game-tile:hover {
  background-color: rgba(128, 128, 128, 0.12);
}
"""


class StaleRequest(Exception):
    pass


def deliver(callback, result):
    def idle():
        try:
            callback(result)
        except Exception:
            traceback.print_exc()
        return GLib.SOURCE_REMOVE

    GLib.idle_add(idle)


class WorkerPool:
    def __init__(self, workers, name):
        self._queue = queue.Queue()
        for index in range(workers):
            thread = threading.Thread(
                target=self._run,
                name=f"{name}-{index}",
                daemon=True,
            )
            thread.start()

    def submit(self, function, callback):
        self._queue.put((function, callback))

    def _run(self):
        while True:
            function, callback = self._queue.get()
            try:
                result = function()
            except Exception as error:
                result = error
            deliver(callback, result)


def format_chat_time(value):
    if not isinstance(value, str) or not value.strip():
        return ""
    text = value.strip().replace("Z", "+00:00")
    try:
        stamp = datetime.fromisoformat(text)
    except ValueError:
        return ""
    if stamp.tzinfo is None:
        stamp = stamp.replace(tzinfo=timezone.utc)
    local = stamp.astimezone()
    now = datetime.now().astimezone()
    if local.date() == now.date():
        return local.strftime("%H:%M")
    if local.year == now.year:
        return local.strftime("%d %b %H:%M")
    return local.strftime("%d %b %Y")


def format_server_location(location):
    if not isinstance(location, dict):
        return ""
    code = location.get("country_code")
    flag = ""
    if isinstance(code, str) and len(code.strip()) == 2 and code.strip().isalpha():
        flag = "".join(
            chr(0x1F1E6 + ord(letter) - ord("A"))
            for letter in code.strip().upper()
        )
    place = location.get("city") or location.get("country")
    place = place.strip() if isinstance(place, str) and place.strip() else ""
    return f"{flag} {place}".strip()


def _parse_utc(value):
    if not isinstance(value, str) or not value.strip():
        return None
    text = value.strip().replace("Z", "+00:00")
    try:
        stamp = datetime.fromisoformat(text)
    except ValueError:
        return None
    if stamp.tzinfo is None:
        stamp = stamp.replace(tzinfo=timezone.utc)
    return stamp.astimezone(timezone.utc)


def format_profile_date(value):
    stamp = _parse_utc(value)
    if stamp is None:
        return ""
    return stamp.strftime("%d %b %Y")


def format_relative_time(value):
    stamp = _parse_utc(value)
    if stamp is None:
        return ""
    delta = max(
        (datetime.now(timezone.utc) - stamp).total_seconds(), 0.0
    )
    if delta < 60:
        return "just now"
    if delta < 3600:
        minutes = int(delta // 60)
        return f"{minutes} min ago"
    if delta < 86400:
        hours = int(delta // 3600)
        return f"{hours} h ago"
    if delta < 86400 * 30:
        days = int(delta // 86400)
        return f"{days} d ago"
    if delta < 86400 * 365:
        months = int(delta // (86400 * 30))
        return f"{months} month" + ("" if months == 1 else "s") + " ago"
    years = int(delta // (86400 * 365))
    return f"{years} year" + ("" if years == 1 else "s") + " ago"


def format_account_age(value):
    stamp = _parse_utc(value)
    if stamp is None:
        return ""
    days = int(max((datetime.now(timezone.utc) - stamp).total_seconds(), 0) // 86400)
    if days < 1:
        return "less than a day"
    if days < 30:
        return f"{days} day" + ("" if days == 1 else "s")
    if days < 365:
        months = max(days // 30, 1)
        return f"{months} month" + ("" if months == 1 else "s")
    years = max(days // 365, 1)
    return f"{years} year" + ("" if years == 1 else "s")


def format_friend_origin(value):
    if not isinstance(value, str) or not value.strip():
        return ""
    key = value.strip()
    names = {
        "InGame": "In a game",
        "Search": "Search",
        "Profile": "Profile",
        "ProfileLink": "Profile link",
        "FriendsList": "Friends list",
        "PeopleYouMayKnow": "People You May Know",
        "SocialTabsPage": "Social tab",
    }
    if key in names:
        return names[key]
    spaced = "".join(" " + ch if ch.isupper() else ch for ch in key).strip()
    spaced = spaced.replace("_", " ")
    return spaced[:1].upper() + spaced[1:] if spaced else ""


def format_uptime(seconds):
    if (
        not isinstance(seconds, (int, float))
        or isinstance(seconds, bool)
        or seconds < 0
    ):
        return ""
    seconds = int(seconds)
    days, remainder = divmod(seconds, 86400)
    hours, remainder = divmod(remainder, 3600)
    minutes = remainder // 60
    parts = []
    if days:
        parts.append(f"{days}d")
    if hours:
        parts.append(f"{hours}h")
    if not days and minutes:
        parts.append(f"{minutes}m")
    if not parts:
        parts.append("<1m")
    return " ".join(parts)


def server_uptime_seconds(server, location):
    if not isinstance(location, dict):
        return None
    stamp = _parse_utc(location.get("first_seen"))
    if stamp is None:
        return None
    return max((datetime.now(timezone.utc) - stamp).total_seconds(), 0.0)


def server_version(server, location):
    version = location.get("place_version") if isinstance(location, dict) else None
    if version is None and isinstance(server, dict):
        version = server.get("version")
    if isinstance(version, bool) or not isinstance(version, int) or version <= 0:
        return ""
    return f"v{version}"


def rate_limit_wait(error):
    if isinstance(error, api.RateLimitError):
        return error.retry_after
    if isinstance(error, api.HttpError) and error.status == 429:
        return error.retry_after or api.SERVER_WINDOW_SECONDS
    return None


def rate_limit_message(error):
    wait = rate_limit_wait(error)
    if wait is None:
        return None
    seconds = max(int(wait + 0.999), 1)
    return (
        f"Roblox rate-limited the server list. Wait {seconds} s, then try again "
        "(limit: 3 requests per minute)."
    )


def fetch_texture(pool, url, callback, is_current):
    def load():
        path = api.download_thumbnail(url)
        try:
            with open(path, "rb") as cached:
                data = cached.read()
            if not data:
                raise ValueError("empty image")
            return Gdk.Texture.new_from_bytes(GLib.Bytes.new(data))
        except GLib.Error as error:
            print(f"roblox-launcher: bad image: {error}", file=sys.stderr)
            try:
                os.unlink(path)
            except OSError:
                pass
            raise

    def done(result):
        if not is_current() or isinstance(result, Exception):
            return
        callback(result)

    pool.submit(load, done)


class GameListItem(GObject.Object):
    __gtype_name__ = "RobloxLauncherGameItem"

    def __init__(self, game):
        super().__init__()
        self.game = game


class GameTile(Gtk.Box):
    __gtype_name__ = "RobloxLauncherGameTile"

    def __init__(self):
        super().__init__(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        self.add_css_class("game-tile")
        self.set_size_request(GAME_TILE_WIDTH, -1)
        self.set_valign(Gtk.Align.START)
        self.set_halign(Gtk.Align.CENTER)

        thumb = Gtk.Overlay()
        thumb.add_css_class("thumb-frame")
        thumb.set_overflow(Gtk.Overflow.HIDDEN)
        thumb.set_size_request(GAME_THUMB_WIDTH, GAME_THUMB_HEIGHT)
        thumb.set_halign(Gtk.Align.CENTER)
        placeholder = Gtk.Image.new_from_icon_name("insert-image-symbolic")
        placeholder.set_pixel_size(36)
        placeholder.set_halign(Gtk.Align.CENTER)
        placeholder.set_valign(Gtk.Align.CENTER)
        placeholder.add_css_class("dim-label")
        thumb.set_child(placeholder)
        picture = Gtk.Picture()
        picture.set_content_fit(Gtk.ContentFit.COVER)
        picture.set_can_shrink(True)
        picture.set_halign(Gtk.Align.FILL)
        picture.set_valign(Gtk.Align.FILL)
        picture.set_hexpand(True)
        picture.set_vexpand(True)
        thumb.add_overlay(picture)
        thumb.set_measure_overlay(picture, False)
        self.append(thumb)

        title = Gtk.Label()
        title.set_xalign(0.0)
        title.set_ellipsize(Pango.EllipsizeMode.END)
        title.set_wrap(True)
        title.set_wrap_mode(Pango.WrapMode.WORD_CHAR)
        title.set_lines(2)
        title.set_max_width_chars(30)
        title.add_css_class("heading")
        self.append(title)

        subtitle = Gtk.Label()
        subtitle.set_xalign(0.0)
        subtitle.set_ellipsize(Pango.EllipsizeMode.END)
        subtitle.set_max_width_chars(32)
        subtitle.add_css_class("dim-label")
        self.append(subtitle)

        self.picture = picture
        self.placeholder = placeholder
        self.title = title
        self.subtitle = subtitle


class GameGridView(Gtk.Box):
    def __init__(self, api_pool, thumb_pool, on_open):
        super().__init__(orientation=Gtk.Orientation.VERTICAL)
        self.set_hexpand(True)
        self.set_vexpand(True)
        self._api_pool = api_pool
        self._thumb_pool = thumb_pool
        self._on_open = on_open
        self._generation = 0
        self._retry = None
        self._thumb_urls = {}
        self._bound = {}
        self._bind_counter = 0
        self._tiles = set()
        self._all_games = []
        self._visible_count = 0
        self._columns = 0
        self._size_timer = 0

        self._stack = Gtk.Stack()
        self._stack.set_transition_type(Gtk.StackTransitionType.CROSSFADE)
        self._stack.set_hexpand(True)
        self._stack.set_vexpand(True)
        self.append(self._stack)

        loading = Adw.StatusPage(
            title="Loading games…",
            description="Fetching games from Roblox.",
        )
        spinner = Adw.Spinner()
        spinner.set_size_request(32, 32)
        loading.set_child(spinner)
        self._stack.add_named(loading, "loading")

        self._error = Adw.StatusPage(
            icon_name="dialog-warning-symbolic",
            title="Could not load games",
            description="Check your connection and try again.",
        )
        retry_button = Gtk.Button(label="Try Again")
        retry_button.add_css_class("pill")
        retry_button.add_css_class("suggested-action")
        retry_button.set_halign(Gtk.Align.CENTER)
        retry_button.connect("clicked", self._on_retry_clicked)
        self._error.set_child(retry_button)
        self._stack.add_named(self._error, "error")

        self._empty = Adw.StatusPage(
            icon_name="system-search-symbolic",
            title="No games found",
            description="Try again later.",
        )
        self._stack.add_named(self._empty, "empty")

        scroller = Gtk.ScrolledWindow()
        scroller.set_hexpand(True)
        scroller.set_vexpand(True)
        scroller.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        self._model = Gio.ListStore.new(GameListItem)
        self._selection = Gtk.NoSelection.new(self._model)
        self._factory = Gtk.SignalListItemFactory()
        self._factory.connect("setup", self._on_setup)
        self._factory.connect("bind", self._on_bind)
        self._factory.connect("unbind", self._on_unbind)
        self._factory.connect("teardown", self._on_teardown)
        self._grid = Gtk.GridView()
        self._grid.set_model(self._selection)
        self._grid.set_factory(self._factory)
        self._grid.set_min_columns(1)
        self._grid.set_max_columns(6)
        self._grid.set_single_click_activate(True)
        self._grid.set_hexpand(True)
        self._grid.set_vexpand(True)
        self._grid.set_margin_top(12)
        self._grid.set_margin_bottom(18)
        self._grid.set_margin_start(18)
        self._grid.set_margin_end(18)
        self._grid.connect("activate", self._on_activate)
        self.connect("map", self._on_map_view)
        self.connect("unmap", self._on_unmap_view)
        scroller.set_child(self._grid)

        content = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        content.set_hexpand(True)
        content.set_vexpand(True)
        content.append(scroller)
        self._more_box = Gtk.Box(
            orientation=Gtk.Orientation.HORIZONTAL, spacing=10
        )
        self._more_box.set_halign(Gtk.Align.CENTER)
        self._more_box.set_margin_bottom(14)
        self._more_label = Gtk.Label()
        self._more_label.add_css_class("dim-label")
        self._more_box.append(self._more_label)
        self._more_button = Gtk.Button(label="Load More")
        self._more_button.add_css_class("pill")
        self._more_button.connect("clicked", self._on_more_clicked)
        self._more_box.append(self._more_button)
        self._more_box.set_visible(False)
        content.append(self._more_box)
        self._stack.add_named(content, "content")

    def set_empty_text(self, title, description):
        self._empty.set_title(title)
        self._empty.set_description(description)

    def show_loading(self, retry=None):
        self._generation += 1
        self._retry = retry
        self._stack.set_visible_child_name("loading")

    def load(self, fetch, retry=None, on_games=None):
        self.show_loading(retry)
        generation = self._generation

        def done(result):
            if generation != self._generation:
                return
            if isinstance(result, StaleRequest):
                return
            if isinstance(result, Exception):
                print(f"roblox-launcher: {result}", file=sys.stderr)
                self._stack.set_visible_child_name("error")
                return
            if on_games is not None:
                on_games(result)
            self.set_games(result, retry)

        self._api_pool.submit(fetch, done)

    def set_games(self, games, retry=None):
        self._generation += 1
        generation = self._generation
        self._retry = retry
        self._all_games = list(games)
        self._visible_count = min(GAME_PAGE_SIZE, len(self._all_games))

        if not self._all_games:
            self._model.splice(0, self._model.get_n_items(), [])
            self._more_box.set_visible(False)
            self._stack.set_visible_child_name("empty")
            return

        visible = self._all_games[: self._visible_count]
        items = [GameListItem(game) for game in visible]
        self._model.splice(0, self._model.get_n_items(), items)
        self._update_more()
        self._stack.set_visible_child_name("content")
        self._fetch_thumb_urls(visible, generation)

    def _on_more_clicked(self, _button):
        if self._visible_count >= len(self._all_games):
            return
        next_count = min(
            self._visible_count + GAME_PAGE_SIZE, len(self._all_games)
        )
        added = self._all_games[self._visible_count : next_count]
        self._visible_count = next_count
        items = [GameListItem(game) for game in added]
        self._model.splice(self._model.get_n_items(), 0, items)
        self._update_more()
        self._fetch_thumb_urls(added, self._generation)

    def _update_more(self):
        remaining = len(self._all_games) - self._visible_count
        if remaining <= 0:
            self._more_box.set_visible(False)
            return
        self._more_label.set_text(
            f"Showing {self._visible_count} of {len(self._all_games)}"
        )
        self._more_box.set_visible(True)

    def _fetch_thumb_urls(self, games, generation):
        missing = list(
            dict.fromkeys(
                game.get("universe_id")
                for game in games
                if game.get("universe_id") is not None
                and game.get("universe_id") not in self._thumb_urls
            )
        )
        if not missing:
            return

        def got_urls(result):
            if generation != self._generation or isinstance(result, Exception):
                return
            self._thumb_urls.update(result)
            for picture, (token, universe_id, placeholder) in list(
                self._bound.items()
            ):
                url = self._thumb_urls.get(universe_id)
                if (
                    url
                    and picture.get_paintable() is None
                    and self.get_mapped()
                ):
                    self._load_texture(
                        url, picture, placeholder, token, generation
                    )

        self._api_pool.submit(
            lambda: api.fetch_thumbnail_urls(missing), got_urls
        )

    def _on_setup(self, _factory, list_item):
        tile = GameTile()
        self._tiles.add(tile)
        list_item.set_child(tile)

    def _on_bind(self, _factory, list_item):
        tile = list_item.get_child()
        game = list_item.get_item().game
        tile.title.set_text(game["name"])
        subtitle_text = f"{api.format_count(game['players'])} playing"
        creator = game.get("creator")
        if creator:
            subtitle_text += f" - {creator}"
        tile.subtitle.set_text(subtitle_text)
        tile.set_tooltip_text(f"Open {game['name']}")

        self._bind_counter += 1
        token = self._bind_counter
        universe_id = game.get("universe_id")
        self._bound[tile.picture] = (token, universe_id, tile.placeholder)
        tile.picture.set_paintable(None)
        tile.placeholder.set_visible(True)
        if universe_id is not None and self.get_mapped():
            url = self._thumb_urls.get(universe_id)
            if url:
                self._load_texture(
                    url,
                    tile.picture,
                    tile.placeholder,
                    token,
                    self._generation,
                )

    def _on_unbind(self, _factory, list_item):
        tile = list_item.get_child()
        self._bound.pop(tile.picture, None)
        tile.picture.set_paintable(None)
        tile.placeholder.set_visible(True)
        tile.title.set_text("")
        tile.subtitle.set_text("")
        tile.set_tooltip_text(None)

    def _on_teardown(self, _factory, list_item):
        tile = list_item.get_child()
        if tile is not None:
            self._bound.pop(tile.picture, None)
            self._tiles.discard(tile)
        list_item.set_child(None)

    def _on_activate(self, _grid, position):
        item = self._selection.get_item(position)
        if item is not None:
            self._on_open(item.game)

    def _poll_width(self):
        if not self.get_mapped():
            self._size_timer = 0
            return GLib.SOURCE_REMOVE
        self._update_columns()
        return GLib.SOURCE_CONTINUE

    def _update_columns(self):
        width = self.get_width()
        if width <= 0:
            width = self._grid.get_width()
        if width <= 0:
            return
        usable = max(width - 36, GAME_TILE_WIDTH)
        columns = max(1, min(GAME_MAX_COLUMNS, usable // GAME_TILE_WIDTH))
        if columns == self._columns:
            return
        self._columns = columns
        self._grid.set_max_columns(columns)

    def _on_map_view(self, _widget):
        self._update_columns()
        if not self._size_timer:
            self._size_timer = GLib.timeout_add(150, self._poll_width)
        for picture, (token, universe_id, placeholder) in list(
            self._bound.items()
        ):
            if universe_id is None or picture.get_paintable() is not None:
                continue
            url = self._thumb_urls.get(universe_id)
            if url:
                self._load_texture(
                    url, picture, placeholder, token, self._generation
                )

    def _on_unmap_view(self, _widget):
        if self._size_timer:
            GLib.source_remove(self._size_timer)
            self._size_timer = 0
        for picture, (_token, _universe_id, placeholder) in self._bound.items():
            picture.set_paintable(None)
            placeholder.set_visible(True)

    def _load_texture(self, url, picture, placeholder, token, generation):
        def is_current():
            if generation != self._generation:
                return False
            entry = self._bound.get(picture)
            return entry is not None and entry[0] == token

        def apply(texture):
            if not is_current() or not self.get_mapped():
                return
            picture.set_paintable(texture)
            placeholder.set_visible(False)

        fetch_texture(self._thumb_pool, url, apply, is_current)

    def _on_retry_clicked(self, _button):
        if self._retry is not None:
            self._retry()


class PeopleSearchView(Gtk.Box):
    def __init__(self, api_pool, thumb_pool, on_profile=None, on_message=None):
        super().__init__(orientation=Gtk.Orientation.VERTICAL)
        self.set_hexpand(True)
        self.set_vexpand(True)
        self._api_pool = api_pool
        self._thumb_pool = thumb_pool
        self._on_profile = on_profile
        self._on_message = on_message
        self._generation = 0
        self._query = ""
        self._cookie = None
        self._friends = []
        self._results = []
        self._state = "idle"
        self._error = ""
        self._retry = None
        self._avatars = {}

        self._stack = Gtk.Stack()
        self._stack.set_transition_type(Gtk.StackTransitionType.CROSSFADE)
        self._stack.set_hexpand(True)
        self._stack.set_vexpand(True)
        self.append(self._stack)

        loading = Adw.StatusPage(
            title="Searching players…",
            description="Looking for Roblox players.",
        )
        spinner = Adw.Spinner()
        spinner.set_size_request(32, 32)
        loading.set_child(spinner)
        self._stack.add_named(loading, "loading")

        self._error_page = Adw.StatusPage(
            icon_name="dialog-warning-symbolic",
            title="Could not search players",
            description="Check your connection and try again.",
        )
        retry = Gtk.Button(label="Try Again")
        retry.add_css_class("pill")
        retry.add_css_class("suggested-action")
        retry.set_halign(Gtk.Align.CENTER)
        retry.connect("clicked", self._on_retry_clicked)
        self._error_page.set_child(retry)
        self._stack.add_named(self._error_page, "error")

        self._empty_page = Adw.StatusPage(
            icon_name="system-search-symbolic",
            title="No players found",
            description="Try another player name.",
        )
        self._stack.add_named(self._empty_page, "empty")

        scroller = Gtk.ScrolledWindow()
        scroller.set_hexpand(True)
        scroller.set_vexpand(True)
        scroller.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        clamp = Adw.Clamp(maximum_size=840, tightening_threshold=760)
        self._content = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        self._content.set_margin_top(12)
        self._content.set_margin_bottom(24)
        self._content.set_margin_start(18)
        self._content.set_margin_end(18)
        clamp.set_child(self._content)
        scroller.set_child(clamp)
        self._stack.add_named(scroller, "content")

    def _on_retry_clicked(self, _button):
        if self._retry is not None:
            self._retry()

    def _local_matches(self):
        query = self._query.casefold()
        if not query:
            return []
        matches = []
        for friend in self._friends:
            display = str(friend.get("display_name") or "")
            username = str(friend.get("name") or "")
            if query in display.casefold() or query in username.casefold():
                matches.append(friend)
        matches.sort(
            key=lambda friend: (
                friend.get("display_name") or friend.get("name") or ""
            ).lower()
        )
        return matches

    def show_loading(self, query=""):
        self._generation += 1
        self._query = query or ""
        self._results = []
        self._state = "loading"
        self._error = ""
        self._render()

    def set_friends(self, friends):
        self._friends = list(friends or [])
        if self._query:
            self._render()

    def load(self, query, cookie=None, friends=None, retry=None):
        self._generation += 1
        generation = self._generation
        self._query = query or ""
        self._cookie = cookie
        if friends is not None:
            self._friends = list(friends)
        self._retry = retry
        self._results = []
        self._error = ""
        self._state = "loading"
        self._render()
        if not self._query:
            self._state = "empty"
            self._render()
            return

        def done(result):
            if generation != self._generation:
                return
            if isinstance(result, StaleRequest):
                return
            if isinstance(result, Exception):
                if isinstance(result, api.HttpError) and result.status == 429:
                    wait = result.retry_after
                    if wait:
                        seconds = max(int(wait + 0.999), 1)
                        self._error = (
                            f"Roblox rate-limited player search. Wait {seconds} s "
                            "and try again."
                        )
                    else:
                        self._error = (
                            "Roblox rate-limited player search. Wait about a "
                            "minute and try again."
                        )
                else:
                    print(f"roblox-launcher: player search: {result}", file=sys.stderr)
                    self._error = (
                        "Could not search players. Check your connection and try again."
                    )
                self._state = "error"
                self._render()
                return
            self._results = list(result or [])
            self._state = "ready"
            self._render()

        self._api_pool.submit(
            lambda: api.fetch_user_search(self._query, cookie=self._cookie), done
        )

    def _clear_content(self):
        child = self._content.get_first_child()
        while child is not None:
            next_child = child.get_next_sibling()
            self._content.remove(child)
            child = next_child

    def _append_section(self, title, detail, users, is_friend):
        row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        heading = Gtk.Label(label=title)
        heading.set_xalign(0.0)
        heading.set_hexpand(True)
        heading.add_css_class("heading")
        row.append(heading)
        if detail:
            note = Gtk.Label(label=detail)
            note.add_css_class("dim-label")
            row.append(note)
        self._content.append(row)
        listbox = Gtk.ListBox()
        listbox.add_css_class("boxed-list")
        listbox.set_selection_mode(Gtk.SelectionMode.NONE)
        listbox.set_valign(Gtk.Align.START)
        mapping = {}
        for user in users:
            widget, avatar = self._make_user_row(user, is_friend)
            mapping[widget] = user
            self._avatars[user["id"]] = avatar
            listbox.append(widget)
        listbox.connect(
            "row-activated",
            lambda _lb, widget, mapping=mapping: self._on_profile(
                mapping[widget]["id"],
                mapping[widget].get("display_name")
                or mapping[widget]["name"],
            )
            if widget in mapping and self._on_profile is not None
            else None,
        )
        self._content.append(listbox)

    def _make_user_row(self, user, is_friend):
        name = user.get("display_name") or user.get("name") or "Roblox user"
        username = user.get("name") or "unknown"
        row = Gtk.ListBoxRow()
        row.set_selectable(False)
        row.set_activatable(self._on_profile is not None)
        inner = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
        inner.set_margin_top(8)
        inner.set_margin_bottom(8)
        inner.set_margin_start(12)
        inner.set_margin_end(12)
        avatar = Adw.Avatar.new(36, name, True)
        avatar.set_valign(Gtk.Align.CENTER)
        inner.append(avatar)
        texts = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=1)
        texts.set_hexpand(True)
        texts.set_valign(Gtk.Align.CENTER)
        name_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=4)
        display = Gtk.Label(label=name)
        display.set_xalign(0.0)
        display.set_ellipsize(Pango.EllipsizeMode.END)
        display.add_css_class("row-title")
        name_row.append(display)
        if user.get("verified"):
            badge = Gtk.Image.new_from_icon_name("object-select-symbolic")
            badge.set_valign(Gtk.Align.CENTER)
            badge.set_tooltip_text("Verified")
            name_row.append(badge)
        texts.append(name_row)
        username_label = Gtk.Label(label="@" + username)
        username_label.set_xalign(0.0)
        username_label.set_ellipsize(Pango.EllipsizeMode.END)
        username_label.add_css_class("dim-label")
        texts.append(username_label)
        inner.append(texts)
        if is_friend and self._on_message is not None:
            message = Gtk.Button()
            message.set_child(
                Gtk.Image.new_from_icon_name("mail-unread-symbolic")
            )
            message.set_tooltip_text(f"Message {name}")
            message.add_css_class("flat")
            message.set_valign(Gtk.Align.CENTER)
            message.connect(
                "clicked",
                lambda _button, user_id=user["id"], display_name=name: self._on_message(
                    user_id, display_name
                ),
            )
            inner.append(message)
        if self._on_profile is not None:
            chevron = Gtk.Image.new_from_icon_name("go-next-symbolic")
            chevron.set_valign(Gtk.Align.CENTER)
            chevron.add_css_class("dim-label")
            inner.append(chevron)
            row.set_tooltip_text(f"Open {name}'s profile")
        row.set_child(inner)
        return row, avatar

    def _render(self):
        self._clear_content()
        self._avatars = {}
        local = self._local_matches()
        local_ids = {friend["id"] for friend in local}
        remote = [
            user for user in self._results if user.get("id") not in local_ids
        ]
        if self._state in ("idle", "loading") and not local:
            self._stack.set_visible_child_name("loading")
            return
        if self._state == "error" and not local:
            self._error_page.set_description(self._error)
            self._stack.set_visible_child_name("error")
            return
        if self._state == "empty" or (
            self._state == "ready" and not local and not remote
        ):
            self._stack.set_visible_child_name("empty")
            return
        if local:
            self._append_section(
                "Friends",
                f"{len(local)} matching",
                local,
                is_friend=True,
            )
        if remote:
            self._append_section(
                "Players",
                f"{len(remote)} matching",
                remote,
                is_friend=False,
            )
        if self._state == "loading":
            label = Gtk.Label(label="Searching Roblox players…")
            label.set_xalign(0.0)
            label.add_css_class("dim-label")
            self._content.append(label)
        elif self._state == "error":
            label = Gtk.Label(label=self._error)
            label.set_xalign(0.0)
            label.set_wrap(True)
            label.add_css_class("dim-label")
            self._content.append(label)
            if self._retry is not None:
                retry = Gtk.Button(label="Try Again")
                retry.add_css_class("pill")
                retry.set_halign(Gtk.Align.START)
                retry.connect("clicked", self._on_retry_clicked)
                self._content.append(retry)
        elif self._state == "ready" and not remote and local:
            label = Gtk.Label(label="No other players found.")
            label.set_xalign(0.0)
            label.add_css_class("dim-label")
            self._content.append(label)
        self._stack.set_visible_child_name("content")
        user_ids = list(self._avatars)
        if not user_ids:
            return
        generation = self._generation

        def got_urls(result):
            if generation != self._generation or isinstance(result, Exception):
                return
            for user_id, url in result.items():
                avatar = self._avatars.get(user_id)
                if avatar is None:
                    continue
                fetch_texture(
                    self._thumb_pool,
                    url,
                    avatar.set_custom_image,
                    lambda: generation == self._generation,
                )

        self._api_pool.submit(lambda: api.fetch_headshot_urls(user_ids), got_urls)


class SearchView(Gtk.Box):
    def __init__(
        self, api_pool, thumb_pool, on_open, on_profile=None, on_message=None
    ):
        super().__init__(orientation=Gtk.Orientation.VERTICAL)
        self.set_hexpand(True)
        self.set_vexpand(True)
        self._stack = Adw.ViewStack()
        self._stack.set_hexpand(True)
        self._stack.set_vexpand(True)
        self.games = GameGridView(api_pool, thumb_pool, on_open)
        self.games.set_empty_text("No games found", "Try another game name.")
        self.people = PeopleSearchView(
            api_pool, thumb_pool, on_profile=on_profile, on_message=on_message
        )
        self._stack.add_titled_with_icon(
            self.games, "games", "Games", "view-grid-symbolic"
        )
        self._stack.add_titled_with_icon(
            self.people, "people", "People", "emoji-people-symbolic"
        )
        top = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL)
        top.set_margin_top(10)
        top.set_margin_bottom(2)
        top.set_margin_start(18)
        top.set_margin_end(18)
        switcher = Adw.ViewSwitcher()
        switcher.set_stack(self._stack)
        switcher.set_policy(Adw.ViewSwitcherPolicy.WIDE)
        switcher.set_halign(Gtk.Align.START)
        top.append(switcher)
        self.append(top)
        self.append(self._stack)
        self._stack.set_visible_child_name("games")

    def set_page(self, name):
        if name in ("games", "people"):
            self._stack.set_visible_child_name(name)

    def current_page(self):
        return self._stack.get_visible_child_name() or "games"

    def show_loading(self, query=""):
        self.games.show_loading()
        self.people.show_loading(query)

    def load(self, query, cookie=None, friends=None, retry=None):
        self.games.load(lambda: api.fetch_search(query), retry=retry)
        self.people.load(query, cookie=cookie, friends=friends, retry=retry)


class GameDetailView(Gtk.Box):
    def __init__(
        self,
        api_pool,
        thumb_pool,
        on_play,
        on_join,
        on_toggle_favorite,
        on_auth_error,
        on_request_friends=None,
        on_profile=None,
        on_toast=None,
    ):
        super().__init__(orientation=Gtk.Orientation.VERTICAL)
        self.set_hexpand(True)
        self.set_vexpand(True)
        self._api_pool = api_pool
        self._thumb_pool = thumb_pool
        self._on_play = on_play
        self._on_join = on_join
        self._on_toggle_favorite = on_toggle_favorite
        self._on_auth_error = on_auth_error
        self._on_request_friends = on_request_friends
        self._on_profile = on_profile
        self._on_toast = on_toast
        self._generation = 0
        self._summary = None
        self._cookie = None
        self._details = None
        self._favorite_button = None
        self._favorite_state = False
        self._favorite_pending = False
        self._favorite_universe = None
        self._tab = "overview"
        self._friends = []
        self._view_stack = None
        self._overview_page = None
        self._servers_page = None
        self._badges_page = None
        self._places_page = None
        self._places_stack_page = None
        self._places_body = None
        self._places_load_id = 0
        self._quick_play_button = None
        self._quick_play_pending = False
        self._player_filter_dropdown = None
        self._version_dropdown = None
        self._preferred_button = None
        self._servers_list_body = None
        self._servers_more_button = None
        self._servers_all_button = None
        self._servers_more_status = None
        self._servers_more_row = None
        self._servers_status = None
        self._servers_cursor = None
        self._servers_place_id = None
        self._servers_load_id = 0
        self._servers_seen = set()
        self._servers = []
        self._servers_details = None
        self._include_full = False
        self._all_loading = False
        self._servers_inflight = False
        self._servers_error_row = None
        self._server_locations = {}
        self._locations_requested = set()
        self._sort_dropdown = None
        self._full_switch = None
        self._region_dropdown = None
        self._region_choices = ["All regions"]
        self._region_updating = False
        self._friends_section = None
        self._friends_body = None
        self._private_section = None
        self._private_list_body = None
        self._private_more_button = None
        self._private_more_status = None
        self._private_status = None
        self._private_cursor = None
        self._private_place_id = None
        self._private_load_id = 0
        self._private_seen = set()
        self._private_servers = []
        self._badges_body = None
        self._badges_load_id = 0

        self._stack = Gtk.Stack()
        self._stack.set_transition_type(Gtk.StackTransitionType.CROSSFADE)
        self._stack.set_hexpand(True)
        self._stack.set_vexpand(True)
        self.append(self._stack)

        loading = Adw.StatusPage(
            title="Loading game…",
            description="Fetching game details from Roblox.",
        )
        spinner = Adw.Spinner()
        spinner.set_size_request(32, 32)
        loading.set_child(spinner)
        self._stack.add_named(loading, "loading")

        error = Adw.StatusPage(
            icon_name="dialog-warning-symbolic",
            title="Could not load this game",
            description="Check your connection and try again.",
        )
        retry_button = Gtk.Button(label="Try Again")
        retry_button.add_css_class("pill")
        retry_button.add_css_class("suggested-action")
        retry_button.set_halign(Gtk.Align.CENTER)
        retry_button.connect("clicked", self._on_retry_clicked)
        error.set_child(retry_button)
        self._stack.add_named(error, "error")

        self._scroller = Gtk.ScrolledWindow()
        self._scroller.set_hexpand(True)
        self._scroller.set_vexpand(True)
        self._scroller.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        clamp = Adw.Clamp(maximum_size=900, tightening_threshold=760)
        self._page = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12)
        self._page.set_margin_top(18)
        self._page.set_margin_bottom(24)
        self._page.set_margin_start(18)
        self._page.set_margin_end(18)
        clamp.set_child(self._page)
        self._scroller.set_child(clamp)
        self._stack.add_named(self._scroller, "content")
        self._stack.set_visible_child_name("loading")

    def load(self, game, cookie=None):
        self._summary = game
        self._cookie = cookie
        self._generation += 1
        generation = self._generation
        self._stack.set_visible_child_name("loading")

        def done(result):
            if generation != self._generation:
                return
            if isinstance(result, Exception):
                print(f"roblox-launcher: game details: {result}", file=sys.stderr)
                self._stack.set_visible_child_name("error")
                return
            signed_in = bool(self._cookie)
            if result.get("auth_expired"):
                signed_in = False
                if self._cookie:
                    self._on_auth_error(self._cookie)
            self._populate(result, generation, signed_in)
            self._stack.set_visible_child_name("content")

        self._api_pool.submit(lambda: api.fetch_game_details(game, cookie=cookie), done)

    def _on_retry_clicked(self, _button):
        if self._summary is not None:
            self.load(self._summary, self._cookie)

    def _populate(self, details, generation, signed_in):
        child = self._page.get_first_child()
        while child is not None:
            next_child = child.get_next_sibling()
            self._page.remove(child)
            child = next_child
        self._details = details
        self._favorite_button = None
        self._servers_list_body = None
        self._servers_more_button = None
        self._servers_all_button = None
        self._servers_more_status = None
        self._servers_status = None
        self._servers_cursor = None
        self._servers_load_id += 1
        self._servers = []
        self._private_section = None
        self._private_list_body = None
        self._private_load_id += 1
        self._friends_section = None
        self._friends_body = None
        self._badges_body = None
        self._badges_load_id += 1
        self._places_body = None
        self._places_page = None
        self._places_stack_page = None
        self._places_load_id += 1
        self._quick_play_button = None
        self._quick_play_pending = False
        self._player_filter_dropdown = None
        self._version_dropdown = None
        self._preferred_button = None
        self._view_stack = None
        self._overview_page = None
        self._servers_page = None
        self._badges_page = None
        self._favorite_state = details.get("is_favorited") is True
        self._favorite_pending = False
        self._favorite_universe = details.get("universe_id")

        banner_frame = Gtk.Box()
        banner_frame.add_css_class("banner-frame")
        banner_frame.set_overflow(Gtk.Overflow.HIDDEN)
        banner_frame.set_hexpand(True)
        banner_frame.set_size_request(-1, 300)
        banner_overlay = Gtk.Overlay()
        banner_overlay.set_hexpand(True)
        banner_overlay.set_vexpand(True)
        banner_placeholder = Gtk.Image.new_from_icon_name("insert-image-symbolic")
        banner_placeholder.set_pixel_size(48)
        banner_placeholder.set_halign(Gtk.Align.CENTER)
        banner_placeholder.set_valign(Gtk.Align.CENTER)
        banner_placeholder.add_css_class("dim-label")
        banner_overlay.set_child(banner_placeholder)
        banner_picture = Gtk.Picture()
        banner_picture.set_content_fit(Gtk.ContentFit.COVER)
        banner_picture.set_can_shrink(True)
        banner_picture.set_halign(Gtk.Align.FILL)
        banner_picture.set_valign(Gtk.Align.FILL)
        banner_picture.set_hexpand(True)
        banner_picture.set_vexpand(True)
        banner_overlay.add_overlay(banner_picture)
        banner_overlay.set_measure_overlay(banner_picture, False)
        banner_frame.append(banner_overlay)
        self._page.append(banner_frame)
        banner_url = details.get("banner_url")
        if banner_url:
            def set_banner(texture):
                banner_picture.set_paintable(texture)
                banner_placeholder.set_visible(False)

            fetch_texture(
                self._thumb_pool,
                banner_url,
                set_banner,
                lambda: generation == self._generation,
            )

        header_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
        titles = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        titles.set_hexpand(True)
        title_label = Gtk.Label(label=details["name"])
        title_label.set_xalign(0.0)
        title_label.set_wrap(True)
        title_label.set_wrap_mode(Pango.WrapMode.WORD_CHAR)
        title_label.add_css_class("title-2")
        titles.append(title_label)
        creator = details.get("creator")
        if creator:
            creator_label = Gtk.Label(label=creator)
            creator_label.set_xalign(0.0)
            creator_label.set_ellipsize(Pango.EllipsizeMode.END)
            creator_label.add_css_class("dim-label")
            titles.append(creator_label)
        header_row.append(titles)

        if signed_in and details.get("universe_id") is not None:
            header_row.append(self._make_favorite_button())

        quick_play = Gtk.Button()
        quick_play.add_css_class("pill")
        quick_play.set_valign(Gtk.Align.CENTER)
        quick_play.set_tooltip_text(
            "Quick Play: join the best open server. Set a preferred region in "
            "the Servers tab."
        )
        quick_box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=6)
        quick_box.append(
            Gtk.Image.new_from_icon_name("system-run-symbolic")
        )
        quick_box.append(Gtk.Label(label="Quick Play"))
        quick_play.set_child(quick_box)
        quick_play.connect("clicked", self._on_quick_play)
        self._quick_play_button = quick_play
        header_row.append(quick_play)

        play_button = Gtk.Button()
        play_button.add_css_class("pill")
        play_button.add_css_class("suggested-action")
        play_button.set_valign(Gtk.Align.CENTER)
        play_button.set_tooltip_text("Play in Nightcap")
        play_box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=6)
        play_box.append(Gtk.Image.new_from_icon_name("media-playback-start-symbolic"))
        play_box.append(Gtk.Label(label="Play"))
        play_button.set_child(play_box)
        place_id = details["place_id"]
        play_button.connect("clicked", lambda _button: self._on_play(place_id))
        header_row.append(play_button)
        self._page.append(header_row)

        stats = [
            f"{api.format_count(details['players'])} playing",
            f"{api.format_count(details['visits'])} visits",
        ]
        up_votes = details.get("up_votes", 0)
        down_votes = details.get("down_votes", 0)
        if up_votes + down_votes > 0:
            stats.append(f"{round(up_votes * 100 / (up_votes + down_votes))}% liked")
        favorited = details.get("favorited_count", 0)
        if favorited:
            stats.append(f"{api.format_count(favorited)} favorites")
        stats_label = Gtk.Label(label="  ·  ".join(stats))
        stats_label.set_xalign(0.0)
        stats_label.set_wrap(True)
        stats_label.set_wrap_mode(Pango.WrapMode.WORD_CHAR)
        stats_label.add_css_class("dim-label")
        self._page.append(stats_label)

        meta = []
        if details.get("max_players"):
            meta.append(f"Up to {details['max_players']} players")
        genres = details.get("genres") or []
        if genres:
            meta.append(" / ".join(genres))
        if meta:
            meta_label = Gtk.Label(label="  ·  ".join(meta))
            meta_label.set_xalign(0.0)
            meta_label.set_wrap(True)
            meta_label.add_css_class("dim-label")
            self._page.append(meta_label)

        overview = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        overview.set_margin_top(6)
        has_overview = False

        description = details.get("description", "").strip()
        if description:
            has_overview = True
            heading = Gtk.Label(label="About")
            heading.set_xalign(0.0)
            heading.add_css_class("heading")
            overview.append(heading)
            preview = description
            if len(description) > 400:
                cut = description[:400]
                if " " in cut:
                    cut = cut.rsplit(" ", 1)[0]
                preview = cut.rstrip() + "…"
            description_label = Gtk.Label(label=preview)
            description_label.set_xalign(0.0)
            description_label.set_wrap(True)
            description_label.set_wrap_mode(Pango.WrapMode.WORD_CHAR)
            description_label.set_selectable(True)
            description_label.set_max_width_chars(90)
            overview.append(description_label)
            if preview != description:
                read_more = Gtk.Button(label="Read More")
                read_more.add_css_class("flat")
                read_more.set_halign(Gtk.Align.START)

                def toggle_description(
                    _button,
                    label=description_label,
                    button=read_more,
                    full=description,
                    short=preview,
                ):
                    if button.get_label() == "Show Less":
                        label.set_text(short)
                        button.set_label("Read More")
                    else:
                        label.set_text(full)
                        button.set_label("Show Less")

                read_more.connect("clicked", toggle_description)
                overview.append(read_more)

        screenshots = details.get("screenshots") or []
        if screenshots:
            has_overview = True
            heading = Gtk.Label(label="Screenshots")
            heading.set_xalign(0.0)
            heading.add_css_class("heading")
            overview.append(heading)
            shots_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
            for url in screenshots:
                frame = Gtk.Overlay()
                frame.add_css_class("screenshot-frame")
                frame.set_overflow(Gtk.Overflow.HIDDEN)
                frame.set_size_request(256, 144)
                placeholder = Gtk.Image.new_from_icon_name("insert-image-symbolic")
                placeholder.set_pixel_size(28)
                placeholder.set_halign(Gtk.Align.CENTER)
                placeholder.set_valign(Gtk.Align.CENTER)
                placeholder.add_css_class("dim-label")
                frame.set_child(placeholder)
                picture = Gtk.Picture()
                picture.set_content_fit(Gtk.ContentFit.COVER)
                picture.set_can_shrink(True)
                picture.set_halign(Gtk.Align.FILL)
                picture.set_valign(Gtk.Align.FILL)
                picture.set_hexpand(True)
                picture.set_vexpand(True)
                frame.add_overlay(picture)
                frame.set_measure_overlay(picture, False)
                shots_row.append(frame)

                def apply(texture, picture=picture, placeholder=placeholder):
                    picture.set_paintable(texture)
                    placeholder.set_visible(False)

                fetch_texture(
                    self._thumb_pool,
                    url,
                    apply,
                    lambda: generation == self._generation,
                )
            shots_scroller = Gtk.ScrolledWindow()
            shots_scroller.set_policy(
                Gtk.PolicyType.AUTOMATIC, Gtk.PolicyType.NEVER
            )
            shots_scroller.set_propagate_natural_height(True)
            shots_scroller.set_child(shots_row)
            overview.append(shots_scroller)

        if not has_overview:
            empty = Gtk.Label(label="No description or screenshots for this game.")
            empty.set_xalign(0.0)
            empty.add_css_class("dim-label")
            overview.append(empty)

        self._overview_page = overview
        self._servers_page = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        self._servers_page.set_margin_top(6)
        self._badges_page = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        self._badges_page.set_margin_top(6)
        self._places_page = None
        if details.get("universe_id") is not None:
            self._places_page = Gtk.Box(
                orientation=Gtk.Orientation.VERTICAL, spacing=10
            )
            self._places_page.set_margin_top(6)

        self._view_stack = Adw.ViewStack()
        self._view_stack.set_hexpand(True)
        self._view_stack.add_titled_with_icon(
            overview, "overview", "Overview", "dialog-information-symbolic"
        )
        self._view_stack.add_titled_with_icon(
            self._servers_page, "servers", "Servers", "network-server-symbolic"
        )
        self._view_stack.add_titled_with_icon(
            self._badges_page, "badges", "Badges", "starred-symbolic"
        )
        if self._places_page is not None:
            self._places_stack_page = self._view_stack.add_titled_with_icon(
                self._places_page, "places", "Places", "view-paged-symbolic"
            )
            self._places_stack_page.set_visible(False)
        switcher = Adw.ViewSwitcher()
        switcher.set_stack(self._view_stack)
        switcher.set_policy(Adw.ViewSwitcherPolicy.WIDE)
        switcher.set_halign(Gtk.Align.START)
        self._page.append(switcher)
        self._page.append(self._view_stack)
        self._view_stack.connect("notify::visible-child-name", self._on_tab_changed)
        if self._tab == "places" and self._places_page is None:
            self._tab = "overview"
        if self._tab in ("overview", "servers", "badges", "places"):
            self._view_stack.set_visible_child_name(self._tab)

        self._setup_servers_page(details, generation, signed_in)
        self._setup_badges_page(details, generation)
        self._setup_places_page(details, generation)
        self._scroller.get_vadjustment().set_value(0)

    def _on_tab_changed(self, stack, _pspec):
        name = stack.get_visible_child_name()
        if name:
            self._tab = name
        self._scroller.get_vadjustment().set_value(0)

    def set_friends(self, friends):
        self._friends = list(friends or [])
        self._update_friends_section()
        if self._servers_page is not None and self._servers:
            self._render_server_rows()

    def _make_favorite_button(self):
        button = Gtk.Button()
        button.add_css_class("pill")
        button.set_valign(Gtk.Align.CENTER)
        button.connect("clicked", self._on_favorite_clicked)
        self._favorite_button = button
        self._render_favorite_button()
        return button

    def _render_favorite_button(self):
        if self._favorite_button is None:
            return
        box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=6)
        icon = Gtk.Image.new_from_icon_name(
            "starred-symbolic" if self._favorite_state else "non-starred-symbolic"
        )
        box.append(icon)
        box.append(
            Gtk.Label(label="Favorited" if self._favorite_state else "Favorite")
        )
        self._favorite_button.set_child(box)
        self._favorite_button.set_tooltip_text(
            "Remove from favorites" if self._favorite_state else "Add to favorites"
        )
        self._favorite_button.set_sensitive(not self._favorite_pending)

    def _on_favorite_clicked(self, _button):
        if self._favorite_pending or self._favorite_universe is None:
            return
        desired = not self._favorite_state
        generation = self._generation
        universe_id = self._favorite_universe
        self._favorite_pending = True
        self._render_favorite_button()

        def done(ok):
            if generation != self._generation:
                return
            self._favorite_pending = False
            if ok is True:
                self._favorite_state = desired
            self._render_favorite_button()

        self._on_toggle_favorite(universe_id, desired, done)

    def _clear_box(self, box):
        if box is None:
            return
        child = box.get_first_child()
        while child is not None:
            next_child = child.get_next_sibling()
            box.remove(child)
            child = next_child

    def _toast(self, message):
        if self._on_toast is not None:
            self._on_toast(message)

    def _preferred_region(self):
        try:
            return api.load_settings().get("preferred_region")
        except Exception:
            return None

    def _update_quick_play_tooltip(self):
        if self._quick_play_button is None:
            return
        preferred = self._preferred_region()
        if preferred:
            tip = (
                f"Quick Play: join the best open server in {preferred}, "
                "or another region if none is open."
            )
        else:
            tip = (
                "Quick Play: join the best open server. Set a preferred region "
                "in the Servers tab."
            )
        self._quick_play_button.set_tooltip_text(tip)

    def _update_preferred_button(self):
        if self._preferred_button is None:
            return
        selected = self._selected_region()
        preferred = self._preferred_region()
        if selected is None:
            self._preferred_button.set_sensitive(False)
            self._preferred_button.set_child(
                Gtk.Image.new_from_icon_name("non-starred-symbolic")
            )
            self._preferred_button.set_tooltip_text(
                "Choose a Region filter to set a preferred region for Quick Play."
            )
        else:
            self._preferred_button.set_sensitive(True)
            is_preferred = bool(preferred) and selected == preferred
            self._preferred_button.set_child(
                Gtk.Image.new_from_icon_name(
                    "starred-symbolic" if is_preferred else "non-starred-symbolic"
                )
            )
            if is_preferred:
                tooltip = (
                    f"{preferred} is your preferred region for Quick Play. "
                    "Click to clear it."
                )
            elif preferred:
                tooltip = (
                    f"Set {selected} as preferred region for Quick Play "
                    f"(currently {preferred})."
                )
            else:
                tooltip = f"Set {selected} as preferred region for Quick Play."
            self._preferred_button.set_tooltip_text(tooltip)
        self._update_quick_play_tooltip()

    def _on_preferred_region_clicked(self, _button):
        selected = self._selected_region()
        if selected is None:
            return
        current = self._preferred_region()
        new_region = None if current == selected else selected
        try:
            api.save_settings({"preferred_region": new_region})
        except OSError as error:
            print(f"roblox-launcher: settings: {error}", file=sys.stderr)
            self._toast("Could not save preferred region.")
            return
        self._update_preferred_button()
        if new_region:
            self._toast(f"Preferred region: {new_region}")
        else:
            self._toast("Preferred region cleared")

    def _on_quick_play(self, _button):
        details = self._servers_details or self._details
        if (
            details is None
            or details.get("place_id") is None
            or self._quick_play_pending
        ):
            return
        place_id = details["place_id"]
        preferred = self._preferred_region()
        generation = self._generation
        servers_snapshot = list(self._servers)
        locations_snapshot = dict(self._server_locations)
        self._quick_play_pending = True
        if self._quick_play_button is not None:
            self._quick_play_button.set_sensitive(False)

        def work():
            servers = servers_snapshot
            locations = locations_snapshot
            if not servers:
                page, _cursor = api.fetch_game_servers(
                    place_id, include_full=True
                )
                servers = list(page)
                ids = [server["id"] for server in servers]
                if ids:
                    locations.update(api.fetch_server_locations(place_id, ids))
            open_servers = [
                server for server in servers if not self._server_is_full(server)
            ]
            if not open_servers:
                open_servers = list(servers)
            if not open_servers:
                return None
            pool = open_servers
            if preferred:
                regional = [
                    server
                    for server in open_servers
                    if format_server_location(locations.get(server["id"]))
                    == preferred
                ]
                if regional:
                    pool = regional

            def sort_key(server):
                ping = server.get("ping")
                return (
                    ping is None,
                    ping if ping is not None else 10**9,
                    -server.get("playing", 0),
                )

            chosen = sorted(pool, key=sort_key)[0]
            in_preferred = bool(preferred) and (
                format_server_location(locations.get(chosen["id"])) == preferred
            )
            return chosen["id"], in_preferred

        def done(result):
            if generation != self._generation:
                return
            self._quick_play_pending = False
            if self._quick_play_button is not None:
                self._quick_play_button.set_sensitive(True)
            if isinstance(result, Exception):
                if isinstance(result, StaleRequest):
                    return
                message = rate_limit_message(result)
                if message is None:
                    message = "Could not find a server to join. Try again."
                print(f"roblox-launcher: quick play: {result}", file=sys.stderr)
                self._toast(message)
                return
            if not result:
                self._toast("No servers found to join.")
                return
            server_id, in_preferred = result
            if preferred and not in_preferred:
                self._toast(
                    f"No open {preferred} server. Joined another region."
                )
            elif preferred:
                self._toast(f"Quick Play: joined {preferred}")
            else:
                self._toast("Quick Play: joined the best open server")
            self._on_join(place_id, server_id)

        self._api_pool.submit(work, done)

    def _setup_servers_page(self, details, generation, signed_in):
        self._servers_details = details
        self._servers_place_id = details["place_id"]
        self._servers = []
        self._servers_cursor = None
        self._servers_seen = set()
        self._include_full = False
        self._all_loading = False
        self._servers_inflight = False
        self._servers_error_row = None
        self._server_locations = {}
        self._locations_requested = set()
        self._region_choices = ["All regions"]
        self._region_updating = False

        controls = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        sort_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
        sort_label = Gtk.Label(label="Sort by")
        sort_label.add_css_class("dim-label")
        sort_row.append(sort_label)
        self._sort_dropdown = Gtk.DropDown.new_from_strings(
            [
                "Default",
                "Ping: low to high",
                "Ping: high to low",
                "Players: high to low",
                "Players: low to high",
                "Uptime: longest first",
                "Region: A to Z",
            ]
        )
        self._sort_dropdown.set_selected(0)
        self._sort_dropdown.set_tooltip_text("Sort the loaded servers")
        self._sort_dropdown.connect("notify::selected", self._on_server_sort_changed)
        sort_row.append(self._sort_dropdown)
        spacer = Gtk.Box()
        spacer.set_hexpand(True)
        sort_row.append(spacer)
        refresh = Gtk.Button()
        refresh.set_child(Gtk.Image.new_from_icon_name("view-refresh-symbolic"))
        refresh.set_tooltip_text(
            "Refresh servers (Roblox allows 3 requests per minute)"
        )
        refresh.add_css_class("flat")
        refresh.connect("clicked", self._on_refresh_servers)
        sort_row.append(refresh)
        controls.append(sort_row)

        filter_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
        region_label = Gtk.Label(label="Region")
        region_label.add_css_class("dim-label")
        filter_row.append(region_label)
        self._region_dropdown = Gtk.DropDown.new_from_strings(["All regions"])
        self._region_dropdown.set_selected(0)
        self._region_dropdown.set_tooltip_text(
            "Filter loaded servers by country or city"
        )
        self._region_dropdown.connect(
            "notify::selected", self._on_server_region_changed
        )
        filter_row.append(self._region_dropdown)
        spacer = Gtk.Box()
        spacer.set_hexpand(True)
        filter_row.append(spacer)
        full_label = Gtk.Label(label="Show full servers")
        full_label.add_css_class("dim-label")
        filter_row.append(full_label)
        self._full_switch = Gtk.Switch()
        self._full_switch.set_valign(Gtk.Align.CENTER)
        self._full_switch.set_tooltip_text("Include servers with no free slots")
        self._full_switch.connect("notify::active", self._on_show_full_changed)
        filter_row.append(self._full_switch)
        controls.append(filter_row)

        filter_row2 = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
        players_label = Gtk.Label(label="Players")
        players_label.add_css_class("dim-label")
        filter_row2.append(players_label)
        self._player_filter_dropdown = Gtk.DropDown.new_from_strings(
            [
                "Any players",
                "At least 1 player",
                "At least 25% full",
                "At least 50% full",
                "At least 75% full",
            ]
        )
        self._player_filter_dropdown.set_selected(0)
        self._player_filter_dropdown.set_tooltip_text(
            "Filter loaded servers by how full they are"
        )
        self._player_filter_dropdown.connect(
            "notify::selected", self._on_server_filter_changed
        )
        filter_row2.append(self._player_filter_dropdown)
        version_label = Gtk.Label(label="Version")
        version_label.add_css_class("dim-label")
        filter_row2.append(version_label)
        self._version_dropdown = Gtk.DropDown.new_from_strings(
            ["All versions", "Latest only"]
        )
        self._version_dropdown.set_selected(0)
        self._version_dropdown.set_tooltip_text(
            "Show only servers on the newest loaded place version"
        )
        self._version_dropdown.connect(
            "notify::selected", self._on_server_filter_changed
        )
        filter_row2.append(self._version_dropdown)
        spacer = Gtk.Box()
        spacer.set_hexpand(True)
        filter_row2.append(spacer)
        self._preferred_button = Gtk.Button()
        self._preferred_button.add_css_class("flat")
        self._preferred_button.set_child(
            Gtk.Image.new_from_icon_name("non-starred-symbolic")
        )
        self._preferred_button.connect(
            "clicked", self._on_preferred_region_clicked
        )
        filter_row2.append(self._preferred_button)
        controls.append(filter_row2)
        self._update_preferred_button()
        self._servers_page.append(controls)

        if signed_in:
            self._friends_section = Gtk.Box(
                orientation=Gtk.Orientation.VERTICAL, spacing=6
            )
            friends_heading = Gtk.Label(label="Friends in this game")
            friends_heading.set_xalign(0.0)
            friends_heading.add_css_class("heading")
            self._friends_section.append(friends_heading)
            self._friends_body = Gtk.Box(
                orientation=Gtk.Orientation.VERTICAL, spacing=6
            )
            self._friends_section.append(self._friends_body)
            self._friends_section.set_visible(False)
            self._servers_page.append(self._friends_section)

        self._servers_status = Gtk.Label(label="Loading servers…")
        self._servers_status.set_xalign(0.0)
        self._servers_status.add_css_class("dim-label")
        self._servers_page.append(self._servers_status)
        self._servers_error_row = Gtk.Box(
            orientation=Gtk.Orientation.HORIZONTAL, spacing=8
        )
        self._servers_error_row.set_visible(False)
        servers_retry = Gtk.Button(label="Try Again")
        servers_retry.add_css_class("pill")
        servers_retry.connect("clicked", self._on_refresh_servers)
        self._servers_error_row.append(servers_retry)
        self._servers_page.append(self._servers_error_row)
        self._servers_list_body = Gtk.Box(
            orientation=Gtk.Orientation.VERTICAL, spacing=8
        )
        self._servers_page.append(self._servers_list_body)

        self._servers_more_status = Gtk.Label()
        self._servers_more_status.set_xalign(0.0)
        self._servers_more_status.add_css_class("dim-label")
        self._servers_more_status.set_visible(False)
        self._servers_page.append(self._servers_more_status)
        more_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        more_row.set_halign(Gtk.Align.CENTER)
        self._servers_more_button = Gtk.Button(label="Load More Servers")
        self._servers_more_button.add_css_class("pill")
        self._servers_more_button.connect(
            "clicked", lambda _button: self._load_more_servers()
        )
        more_row.append(self._servers_more_button)
        self._servers_all_button = Gtk.Button(label="Load All Servers")
        self._servers_all_button.add_css_class("pill")
        self._servers_all_button.set_tooltip_text(
            "Load up to 200 servers, 100 at a time"
        )
        self._servers_all_button.connect("clicked", self._on_load_all_servers)
        more_row.append(self._servers_all_button)
        self._servers_more_row = more_row
        self._servers_page.append(more_row)

        if signed_in:
            self._private_section = Gtk.Box(
                orientation=Gtk.Orientation.VERTICAL, spacing=6
            )
            private_heading_row = Gtk.Box(
                orientation=Gtk.Orientation.HORIZONTAL, spacing=6
            )
            private_heading = Gtk.Label(label="Private Servers")
            private_heading.set_xalign(0.0)
            private_heading.set_hexpand(True)
            private_heading.add_css_class("heading")
            private_heading_row.append(private_heading)
            private_refresh = Gtk.Button()
            private_refresh.set_child(
                Gtk.Image.new_from_icon_name("view-refresh-symbolic")
            )
            private_refresh.set_tooltip_text("Refresh private servers")
            private_refresh.add_css_class("flat")
            private_refresh.connect(
                "clicked",
                lambda _button: self._load_private_servers(details, reset=True),
            )
            private_heading_row.append(private_refresh)
            self._private_section.append(private_heading_row)
            private_note = Gtk.Label(label="Private servers you own or can join.")
            private_note.set_xalign(0.0)
            private_note.add_css_class("dim-label")
            self._private_section.append(private_note)
            self._private_status = Gtk.Label(label="Loading private servers…")
            self._private_status.set_xalign(0.0)
            self._private_status.add_css_class("dim-label")
            self._private_section.append(self._private_status)
            self._private_list_body = Gtk.Box(
                orientation=Gtk.Orientation.VERTICAL, spacing=8
            )
            self._private_section.append(self._private_list_body)
            self._private_more_status = Gtk.Label()
            self._private_more_status.set_xalign(0.0)
            self._private_more_status.add_css_class("dim-label")
            self._private_more_status.set_visible(False)
            self._private_section.append(self._private_more_status)
            self._private_more_button = Gtk.Button(label="Load More Private Servers")
            self._private_more_button.add_css_class("pill")
            self._private_more_button.set_halign(Gtk.Align.CENTER)
            self._private_more_button.set_visible(False)
            self._private_more_button.connect(
                "clicked",
                lambda _button: self._load_private_servers(details, reset=False),
            )
            self._private_section.append(self._private_more_button)
            self._servers_page.append(self._private_section)

        self._update_friends_section()
        self._load_servers(details, reset=True)
        if signed_in:
            self._load_private_servers(details, reset=True)
            if self._on_request_friends is not None:
                self._on_request_friends()

    def _on_server_sort_changed(self, _dropdown, _pspec):
        self._render_server_rows()

    def _on_server_region_changed(self, _dropdown, _pspec):
        if self._region_updating:
            return
        self._update_preferred_button()
        self._render_server_rows()

    def _on_server_filter_changed(self, _dropdown, _pspec):
        self._render_server_rows()
        self._set_server_buttons()

    def _server_place_version(self, server):
        location = self._server_locations.get(server.get("id"))
        version = None
        if isinstance(location, dict):
            version = location.get("place_version")
        if version is None and isinstance(server, dict):
            version = server.get("version")
        if isinstance(version, bool) or not isinstance(version, int):
            version = api.positive_int(version)
        return version if isinstance(version, int) and version > 0 else None

    def _latest_place_version(self):
        versions = []
        for location in self._server_locations.values():
            if not isinstance(location, dict):
                continue
            version = location.get("place_version")
            if isinstance(version, bool) or not isinstance(version, int):
                version = api.positive_int(version)
            if isinstance(version, int) and version > 0:
                versions.append(version)
        return max(versions) if versions else None

    def _server_matches_player_filter(self, server):
        index = (
            self._player_filter_dropdown.get_selected()
            if self._player_filter_dropdown is not None
            else 0
        )
        playing = server.get("playing", 0)
        max_players = server.get("max_players", 0)
        if index == 1:
            return playing >= 1
        if index >= 2 and max_players > 0:
            fraction = {2: 0.25, 3: 0.5, 4: 0.75}.get(index)
            if fraction is not None:
                return playing / max_players >= fraction
        return True

    def _selected_region(self):
        if self._region_dropdown is None:
            return None
        index = self._region_dropdown.get_selected()
        if index <= 0 or index >= len(self._region_choices):
            return None
        return self._region_choices[index]

    def _update_region_filter_options(self):
        if self._region_dropdown is None:
            return
        current = self._selected_region()
        labels = sorted(
            {
                format_server_location(
                    self._server_locations.get(server["id"])
                )
                for server in self._servers
                if format_server_location(
                    self._server_locations.get(server["id"])
                )
            },
            key=str.lower,
        )
        choices = ["All regions"] + labels
        selected = 0
        if current in choices:
            selected = choices.index(current)
        if (
            choices == self._region_choices
            and self._region_dropdown.get_selected() == selected
        ):
            return
        self._region_choices = choices
        self._region_updating = True
        self._region_dropdown.set_model(Gtk.StringList.new(choices))
        self._region_dropdown.set_selected(selected)
        self._region_updating = False
        self._update_preferred_button()

    def _copy_text(self, text, label):
        display = Gdk.Display.get_default()
        if display is not None:
            display.get_clipboard().set(text)
        if self._on_toast is not None:
            self._on_toast(f"{label} copied")

    def _on_show_full_changed(self, switch, _pspec):
        active = switch.get_active()
        if active == self._include_full:
            return
        self._include_full = active
        self._render_server_rows()
        self._set_server_buttons()

    def _on_refresh_servers(self, _button):
        if self._servers_details is None:
            return
        self._load_servers(self._servers_details, reset=True)
        if self._private_section is not None:
            self._load_private_servers(self._servers_details, reset=True)

    def _server_in_place_friends(self, place_id, server_id):
        names = []
        for friend in api.friends_in_place(self._friends, place_id):
            presence = friend.get("presence") or {}
            if presence.get("game_id") == server_id:
                names.append(friend.get("display_name") or friend["name"])
        return names

    def _sort_servers(self, servers):
        index = self._sort_dropdown.get_selected() if self._sort_dropdown else 0
        if index == 1:
            return sorted(
                servers,
                key=lambda server: (
                    server.get("ping") is None,
                    server.get("ping") if server.get("ping") is not None else 10**9,
                ),
            )
        if index == 2:
            return sorted(
                servers,
                key=lambda server: (
                    server.get("ping") is None,
                    -(server.get("ping") or 0),
                ),
            )
        if index == 3:
            return sorted(servers, key=lambda server: -server.get("playing", 0))
        if index == 4:
            return sorted(servers, key=lambda server: server.get("playing", 0))
        if index == 5:

            def uptime_key(server):
                location = self._server_locations.get(server["id"])
                seconds = server_uptime_seconds(server, location)
                return (seconds is None, -(seconds or 0))

            return sorted(servers, key=uptime_key)
        if index == 6:

            def region_key(server):
                label = format_server_location(
                    self._server_locations.get(server["id"])
                )
                return (not label, label.lower())

            return sorted(servers, key=region_key)
        return list(servers)

    @staticmethod
    def _server_is_full(server):
        max_players = server.get("max_players", 0)
        return max_players > 0 and server.get("playing", 0) >= max_players

    def _render_server_rows(self):
        body = self._servers_list_body
        if body is None:
            return
        servers = [
            server
            for server in self._servers
            if self._include_full or not self._server_is_full(server)
        ]
        selected_region = self._selected_region()
        if selected_region is not None:
            servers = [
                server
                for server in servers
                if format_server_location(
                    self._server_locations.get(server["id"])
                )
                == selected_region
            ]
        player_index = (
            self._player_filter_dropdown.get_selected()
            if self._player_filter_dropdown is not None
            else 0
        )
        if player_index > 0:
            servers = [
                server
                for server in servers
                if self._server_matches_player_filter(server)
            ]
        version_index = (
            self._version_dropdown.get_selected()
            if self._version_dropdown is not None
            else 0
        )
        latest_version = self._latest_place_version()
        if version_index > 0 and latest_version is not None:
            servers = [
                server
                for server in servers
                if self._server_place_version(server) == latest_version
            ]
        filters_active = player_index > 0 or (
            version_index > 0 and latest_version is not None
        )
        servers = self._sort_servers(servers)
        self._clear_box(body)
        if not servers:
            if self._servers_status is not None:
                if not self._servers:
                    self._servers_status.set_text("No servers found for this game.")
                elif selected_region is not None and not any(
                    format_server_location(
                        self._server_locations.get(server["id"])
                    )
                    == selected_region
                    for server in self._servers
                ):
                    self._servers_status.set_text(
                        f"No loaded servers in {selected_region}."
                    )
                elif not self._include_full and all(
                    self._server_is_full(server) for server in self._servers
                ):
                    self._servers_status.set_text(
                        "No open servers found. Turn on Show full servers to include full servers."
                    )
                elif filters_active:
                    self._servers_status.set_text(
                        "No servers match the current filters."
                    )
                else:
                    self._servers_status.set_text(
                        "No servers found for this game."
                    )
            return
        if self._servers_error_row is not None:
            self._servers_error_row.set_visible(False)
        listbox = Gtk.ListBox()
        listbox.add_css_class("boxed-list")
        listbox.set_selection_mode(Gtk.SelectionMode.NONE)
        listbox.set_valign(Gtk.Align.START)
        for server in servers:
            listbox.append(self._make_server_row(server, self._servers_place_id))
        body.append(listbox)
        if self._servers_status is not None:
            count = len(servers)
            label = f"Showing {count} server" + ("" if count == 1 else "s")
            if selected_region is not None:
                label += f" in {selected_region}"
            if version_index > 0 and latest_version is not None:
                label += f" · latest version v{latest_version}"
            if self._include_full:
                label += " (including full servers)"
            else:
                full_hidden = sum(
                    1
                    for server in self._servers
                    if self._server_is_full(server)
                    and (
                        selected_region is None
                        or format_server_location(
                            self._server_locations.get(server["id"])
                        )
                        == selected_region
                    )
                )
                if full_hidden:
                    label += f" ({full_hidden} full hidden)"
            self._servers_status.set_text(label)

    def _set_server_buttons(self, loading_more=False):
        has_more = bool(self._servers_cursor)
        if self._servers_more_row is not None:
            self._servers_more_row.set_visible(has_more)
        busy = loading_more or self._all_loading or self._servers_inflight
        for button in (self._servers_more_button, self._servers_all_button):
            if button is not None:
                button.set_sensitive(has_more and not busy)

    def _load_servers(self, details, reset=True):
        generation = self._generation
        if self._servers_list_body is None:
            return
        if self._servers_inflight or self._all_loading:
            return
        if reset:
            self._servers_load_id += 1
            self._servers_place_id = details["place_id"]
            self._servers_cursor = None
            self._servers_seen = set()
            if self._servers_error_row is not None:
                self._servers_error_row.set_visible(False)
            if self._servers_status is not None:
                self._servers_status.set_text(
                    "Refreshing servers…" if self._servers else "Loading servers…"
                )
            if self._servers_more_status is not None:
                self._servers_more_status.set_visible(False)
        self._servers_inflight = True
        load_id = self._servers_load_id
        place_id = self._servers_place_id
        cursor = None if reset else self._servers_cursor
        self._set_server_buttons(loading_more=not reset)

        def done(result):
            if generation != self._generation or load_id != self._servers_load_id:
                return
            if self._servers_list_body is None:
                return
            self._servers_inflight = False
            if isinstance(result, Exception):
                print(f"roblox-launcher: servers: {result}", file=sys.stderr)
                message = rate_limit_message(result)
                if reset:
                    if message is None:
                        message = (
                            f"Could not load servers (HTTP {result.status})."
                            if isinstance(result, api.HttpError)
                            else "Could not load servers."
                        )
                    if self._servers_status is not None:
                        self._servers_status.set_text(message)
                    if self._servers_error_row is not None:
                        self._servers_error_row.set_visible(True)
                else:
                    if self._servers_more_status is not None:
                        self._servers_more_status.set_text(
                            message
                            if message is not None
                            else "Could not load more servers. Try again."
                        )
                        self._servers_more_status.set_visible(True)
                self._set_server_buttons()
                return
            servers, next_cursor = result
            self._servers_cursor = next_cursor
            if reset:
                self._servers = []
                self._servers_seen = set()
            added = []
            for server in servers:
                if server["id"] in self._servers_seen:
                    continue
                self._servers_seen.add(server["id"])
                self._servers.append(server)
                added.append(server)
            if self._servers_error_row is not None:
                self._servers_error_row.set_visible(False)
            if self._servers_more_status is not None:
                self._servers_more_status.set_visible(False)
            self._update_region_filter_options()
            self._update_friends_section()
            self._render_server_rows()
            self._set_server_buttons()
            self._request_server_locations(place_id, added)

        self._api_pool.submit(
            lambda: api.fetch_game_servers(
                place_id, cursor=cursor, include_full=True
            ),
            done,
        )

    def _request_server_locations(self, place_id, servers):
        ids = [
            server["id"]
            for server in servers
            if server["id"] not in self._server_locations
            and server["id"] not in self._locations_requested
        ]
        if not ids:
            return
        self._locations_requested.update(ids)
        generation = self._generation
        load_id = self._servers_load_id
        requested = list(ids)

        def done(result):
            if generation != self._generation or load_id != self._servers_load_id:
                return
            if isinstance(result, Exception) or not result:
                return
            if self._servers_list_body is None:
                return
            self._server_locations.update(result)
            self._update_region_filter_options()
            self._update_friends_section()
            self._render_server_rows()

        self._api_pool.submit(
            lambda: api.fetch_server_locations(place_id, requested), done
        )

    def _load_more_servers(self):
        if self._servers_details is None or self._all_loading:
            return
        self._load_servers(self._servers_details, reset=False)

    def _on_load_all_servers(self, _button):
        if (
            self._servers_details is None
            or self._servers_cursor is None
            or self._all_loading
            or self._servers_inflight
        ):
            return
        generation = self._generation
        load_id = self._servers_load_id
        place_id = self._servers_place_id
        start_cursor = self._servers_cursor
        existing = list(self._servers)
        self._all_loading = True
        self._set_server_buttons()
        if self._servers_status is not None:
            self._servers_status.set_text("Loading more servers…")

        def work():
            servers = list(existing)
            seen = {server["id"] for server in servers}
            cursor = start_cursor
            error = None
            pages = 0
            while cursor and len(servers) < api.MAX_SERVERS_LOAD_ALL and pages < 20:
                try:
                    page, next_cursor = api.fetch_game_servers(
                        place_id, cursor=cursor, include_full=True
                    )
                except Exception as exc:
                    error = exc
                    break
                pages += 1
                for server in page:
                    if server["id"] not in seen:
                        seen.add(server["id"])
                        servers.append(server)
                if not next_cursor or next_cursor == cursor:
                    cursor = None
                    break
                cursor = next_cursor
            return servers, cursor, error

        def done(result):
            if generation != self._generation or load_id != self._servers_load_id:
                return
            self._all_loading = False
            if self._servers_list_body is None:
                return
            servers, cursor, error = result
            known = {server["id"] for server in self._servers}
            added = [server for server in servers if server["id"] not in known]
            self._servers = servers
            self._servers_cursor = cursor
            self._servers_seen = {server["id"] for server in servers}
            self._update_region_filter_options()
            self._update_friends_section()
            self._render_server_rows()
            self._set_server_buttons()
            if error is not None and self._servers_more_status is not None:
                message = rate_limit_message(error)
                if message is None:
                    message = "Could not load all servers. Try again."
                print(
                    f"roblox-launcher: load all servers: {error}", file=sys.stderr
                )
                self._servers_more_status.set_text(message)
                self._servers_more_status.set_visible(True)
            self._request_server_locations(place_id, added)

        self._api_pool.submit(work, done)

    def _update_friends_section(self):
        if self._friends_section is None or self._friends_body is None:
            return
        self._clear_box(self._friends_body)
        place_id = self._servers_place_id
        if place_id is None and self._details is not None:
            place_id = self._details.get("place_id")
        friends = api.friends_in_place(self._friends, place_id)
        self._friends_section.set_visible(bool(friends))
        if not friends:
            return
        servers_by_id = {}
        order = {}
        for index, server in enumerate(self._servers):
            servers_by_id[server["id"]] = server
            order[server["id"]] = index
        for server in self._private_servers:
            servers_by_id.setdefault(server["id"], server)
            order.setdefault(server["id"], len(order))
        groups = {}
        for friend in friends:
            presence = friend.get("presence") or {}
            game_id = presence.get("game_id") or ""
            groups.setdefault(game_id, []).append(friend)

        def group_sort_key(item):
            game_id, members = item
            if game_id in order:
                return (0, order[game_id], "")
            first = members[0]
            return (
                1,
                0,
                (first.get("display_name") or first["name"]).lower(),
            )

        listbox = Gtk.ListBox()
        listbox.add_css_class("boxed-list")
        listbox.set_selection_mode(Gtk.SelectionMode.NONE)
        for number, (game_id, members) in enumerate(
            sorted(groups.items(), key=group_sort_key), start=1
        ):
            members.sort(
                key=lambda friend: (
                    friend.get("display_name") or friend["name"]
                ).lower()
            )
            server = servers_by_id.get(game_id) if game_id else None
            first_presence = members[0].get("presence") or {}
            row = Gtk.ListBoxRow()
            row.set_activatable(False)
            row.set_selectable(False)
            outer = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
            outer.set_margin_top(10)
            outer.set_margin_bottom(10)
            outer.set_margin_start(12)
            outer.set_margin_end(12)

            header = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
            if server is not None and server.get("name"):
                title_text = server["name"]
            else:
                title_text = f"Server {number}"
            heading = Gtk.Label(label=title_text)
            heading.set_xalign(0.0)
            heading.add_css_class("row-title")
            header.append(heading)

            meta_parts = []
            if server is not None:
                playing = server.get("playing", 0)
                max_players = server.get("max_players", 0)
                meta_parts.append(
                    f"{playing} / {max_players} players"
                    if max_players
                    else f"{playing} players"
                )
                server_location = self._server_locations.get(server["id"])
                location_text = format_server_location(server_location)
                if location_text:
                    meta_parts.append(location_text)
                uptime = server_uptime_seconds(server, server_location)
                if uptime is not None:
                    meta_parts.append(f"Up {format_uptime(uptime)}")
                version = server_version(server, server_location)
                if version:
                    meta_parts.append(version)
                if self._server_is_full(server):
                    meta_parts.append("Full")
            elif game_id:
                meta_parts.append("Server details not loaded (not in the list)")
            else:
                meta_parts.append("Server unknown")
            meta = Gtk.Label(label="  ·  ".join(meta_parts))
            meta.set_xalign(0.0)
            meta.set_hexpand(True)
            meta.set_wrap(True)
            meta.set_wrap_mode(Pango.WrapMode.WORD_CHAR)
            meta.add_css_class("dim-label")
            header.append(meta)

            friend_place = first_presence.get("place_id") or first_presence.get(
                "root_place_id"
            )
            if game_id and friend_place is not None:
                full = server is not None and self._server_is_full(server)
                join = Gtk.Button(label="Join Queue" if full else "Join")
                join.add_css_class("pill")
                join.set_valign(Gtk.Align.CENTER)
                if full:
                    join.set_tooltip_text(
                        "Full server. Roblox puts you in the server queue and "
                        "shows your place in the game client."
                    )
                else:
                    join.set_tooltip_text("Join this server")
                access_code = server.get("access_code") if server else None
                join.connect(
                    "clicked",
                    lambda _button, join_place=friend_place, join_game=game_id, code=access_code: self._on_join(
                        join_place, join_game, code
                    ),
                )
                header.append(join)
            outer.append(header)

            for friend in members:
                name = friend.get("display_name") or friend["name"]
                line = Gtk.Box(
                    orientation=Gtk.Orientation.HORIZONTAL, spacing=8
                )
                line.append(Adw.Avatar.new(28, name, True))
                text_box = Gtk.Box(
                    orientation=Gtk.Orientation.VERTICAL, spacing=0
                )
                text_box.set_hexpand(True)
                text_box.set_valign(Gtk.Align.CENTER)
                display = Gtk.Label(label=name)
                display.set_xalign(0.0)
                display.set_ellipsize(Pango.EllipsizeMode.END)
                text_box.append(display)
                username = Gtk.Label(label="@" + friend["name"])
                username.set_xalign(0.0)
                username.set_ellipsize(Pango.EllipsizeMode.END)
                username.add_css_class("dim-label")
                text_box.append(username)
                line.append(text_box)
                if self._on_profile is not None:
                    profile = Gtk.Button(label="Profile")
                    profile.add_css_class("flat")
                    profile.set_valign(Gtk.Align.CENTER)
                    profile.set_tooltip_text(f"View {name}'s profile")
                    profile.connect(
                        "clicked",
                        lambda _button, friend_id=friend["id"], friend_name=name: self._on_profile(
                            friend_id, friend_name
                        ),
                    )
                    line.append(profile)
                outer.append(line)
            row.set_child(outer)
            listbox.append(row)
        self._friends_body.append(listbox)

    def _load_private_servers(self, details, reset=True):
        if self._private_section is None or self._private_list_body is None:
            return
        if not self._cookie:
            self._private_section.set_visible(False)
            return
        generation = self._generation
        cookie = self._cookie
        if reset:
            self._private_load_id += 1
            self._private_place_id = details["place_id"]
            self._private_cursor = None
            self._private_seen = set()
            self._private_servers = []
            self._clear_box(self._private_list_body)
            if self._private_status is not None:
                self._private_status.set_text("Loading private servers…")
            if self._private_more_button is not None:
                self._private_more_button.set_visible(False)
        load_id = self._private_load_id
        place_id = self._private_place_id
        cursor = None if reset else self._private_cursor
        if not reset and self._private_more_button is not None:
            self._private_more_button.set_sensitive(False)

        def done(result):
            if generation != self._generation or load_id != self._private_load_id:
                return
            if self._private_list_body is None:
                return
            if isinstance(result, Exception):
                print(f"roblox-launcher: private servers: {result}", file=sys.stderr)
                if isinstance(result, api.HttpError) and result.status == 401:
                    if cookie:
                        self._on_auth_error(cookie)
                    if self._private_status is not None:
                        self._private_status.set_text(
                            "Sign in again to see private servers."
                        )
                    return
                if reset:
                    if self._private_status is not None:
                        if isinstance(result, api.HttpError) and result.status in (
                            400,
                            403,
                            404,
                        ):
                            self._private_status.set_text(
                                "Private servers are not available for this game."
                            )
                        else:
                            self._private_status.set_text(
                                "Could not load private servers."
                            )
                    retry = Gtk.Button(label="Try Again")
                    retry.add_css_class("pill")
                    retry.set_halign(Gtk.Align.START)
                    retry.connect(
                        "clicked",
                        lambda _button, d=details: self._load_private_servers(
                            d, reset=True
                        ),
                    )
                    self._private_list_body.append(retry)
                else:
                    if self._private_more_button is not None:
                        self._private_more_button.set_sensitive(True)
                    if self._private_more_status is not None:
                        self._private_more_status.set_text(
                            "Could not load more private servers. Try again."
                        )
                        self._private_more_status.set_visible(True)
                return
            servers, next_cursor = result
            self._private_cursor = next_cursor
            for server in servers:
                if server["id"] in self._private_seen:
                    continue
                self._private_seen.add(server["id"])
                self._private_servers.append(server)
            self._render_private_rows()
            if self._private_more_status is not None:
                self._private_more_status.set_visible(False)
            if self._private_more_button is not None:
                self._private_more_button.set_visible(bool(next_cursor))
                self._private_more_button.set_sensitive(True)

        self._api_pool.submit(
            lambda: api.fetch_private_servers(cookie, place_id, cursor=cursor), done
        )

    def _render_private_rows(self):
        body = self._private_list_body
        if body is None:
            return
        self._clear_box(body)
        if not self._private_servers:
            if self._private_status is not None:
                self._private_status.set_text(
                    "No private servers you own or can join."
                )
            return
        if self._private_status is not None:
            count = len(self._private_servers)
            self._private_status.set_text(
                f"{count} private server" + ("" if count == 1 else "s")
            )
        listbox = Gtk.ListBox()
        listbox.add_css_class("boxed-list")
        listbox.set_selection_mode(Gtk.SelectionMode.NONE)
        listbox.set_valign(Gtk.Align.START)
        for server in self._private_servers:
            listbox.append(
                self._make_server_row(
                    server, self._private_place_id, private=True
                )
            )
        body.append(listbox)

    def _make_server_row(self, server, place_id, private=False):
        row = Gtk.ListBoxRow()
        row.set_activatable(False)
        row.set_selectable(False)
        box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
        box.set_margin_top(10)
        box.set_margin_bottom(10)
        box.set_margin_start(12)
        box.set_margin_end(12)

        texts = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=1)
        texts.set_hexpand(True)
        texts.set_valign(Gtk.Align.CENTER)
        playing = server["playing"]
        max_players = server["max_players"]
        full = self._server_is_full(server)
        if private and server.get("name"):
            title_text = server["name"]
        else:
            title_text = (
                f"{playing} / {max_players} players"
                if max_players
                else f"{playing} players"
            )
        title = Gtk.Label(label=title_text)
        title.set_xalign(0.0)
        title.set_ellipsize(Pango.EllipsizeMode.END)
        title.add_css_class("row-title")
        texts.append(title)

        meta_parts = []
        if private:
            meta_parts.append(
                f"{playing} / {max_players} players"
                if max_players
                else f"{playing} players"
            )
            if server.get("owner"):
                meta_parts.append(f"Owner: {server['owner']}")
        location_text = format_server_location(
            self._server_locations.get(server["id"])
        )
        if location_text:
            meta_parts.append(location_text)
        if not private:
            location = self._server_locations.get(server["id"])
            uptime = server_uptime_seconds(server, location)
            if uptime is not None:
                meta_parts.append(f"Up {format_uptime(uptime)}")
            version = server_version(server, location)
            if version:
                meta_parts.append(version)
        if server.get("ping") is not None:
            meta_parts.append(f"Ping {server['ping']} ms")
        if server.get("fps") is not None:
            meta_parts.append(f"{round(server['fps'])} FPS")
        if full:
            meta_parts.append("Full")
        friends_here = self._server_in_place_friends(place_id, server["id"])
        if friends_here:
            meta_parts.append("Friends: " + ", ".join(friends_here))
        if meta_parts:
            meta = Gtk.Label(label="  ·  ".join(meta_parts))
            meta.set_xalign(0.0)
            meta.set_wrap(True)
            meta.set_wrap_mode(Pango.WrapMode.WORD_CHAR)
            meta.add_css_class("dim-label")
            texts.append(meta)
        box.append(texts)

        copy = Gtk.Button()
        copy.set_child(Gtk.Image.new_from_icon_name("edit-copy-symbolic"))
        copy.add_css_class("flat")
        copy.set_valign(Gtk.Align.CENTER)
        copy.set_tooltip_text(f"Copy server ID: {server['id']}")
        copy.connect(
            "clicked",
            lambda _button, text=server["id"]: self._copy_text(
                text, "Server ID"
            ),
        )
        box.append(copy)

        join = Gtk.Button(label="Join Queue" if full else "Join")
        join.add_css_class("pill")
        join.set_valign(Gtk.Align.CENTER)
        if full:
            join.set_tooltip_text(
                "Full server. Roblox puts you in the server queue and shows "
                "your place in the game client."
            )
        else:
            join.set_tooltip_text(
                f"Join this server ({playing}/{max_players})"
                if max_players
                else f"Join this server ({playing} players)"
            )
        access_code = server.get("access_code")
        join.connect(
            "clicked",
            lambda _button, server_id=server["id"], place=place_id, code=access_code: self._on_join(
                place, server_id, code
            ),
        )
        box.append(join)
        row.set_child(box)
        return row

    def _setup_badges_page(self, details, generation):
        self._badges_load_id += 1
        self._clear_box(self._badges_page)
        heading = Gtk.Label(label="Badges")
        heading.set_xalign(0.0)
        heading.add_css_class("heading")
        self._badges_page.append(heading)
        self._badges_body = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        self._badges_page.append(self._badges_body)
        self._load_badges(details, generation)

    def _load_badges(self, details, generation):
        universe_id = details.get("universe_id")
        if universe_id is None or self._badges_body is None:
            return
        self._badges_load_id += 1
        load_id = self._badges_load_id
        self._clear_box(self._badges_body)
        loading = Gtk.Label(label="Loading badges…")
        loading.set_xalign(0.0)
        loading.add_css_class("dim-label")
        self._badges_body.append(loading)

        def done(result):
            if generation != self._generation or load_id != self._badges_load_id:
                return
            if self._badges_body is None:
                return
            self._clear_box(self._badges_body)
            if isinstance(result, Exception):
                print(f"roblox-launcher: badges: {result}", file=sys.stderr)
                label = Gtk.Label(label="Could not load badges.")
                label.set_xalign(0.0)
                label.add_css_class("dim-label")
                self._badges_body.append(label)
                retry = Gtk.Button(label="Try Again")
                retry.add_css_class("pill")
                retry.set_halign(Gtk.Align.START)
                retry.connect(
                    "clicked",
                    lambda _button: self._load_badges(details, generation),
                )
                self._badges_body.append(retry)
                return
            if not result:
                empty = Gtk.Label(label="This game has no badges.")
                empty.set_xalign(0.0)
                empty.add_css_class("dim-label")
                self._badges_body.append(empty)
                return
            count = Gtk.Label(label=f"{len(result)} badges")
            count.set_xalign(0.0)
            count.add_css_class("dim-label")
            self._badges_body.append(count)
            flow = Gtk.FlowBox()
            flow.set_selection_mode(Gtk.SelectionMode.NONE)
            flow.set_homogeneous(True)
            flow.set_max_children_per_line(6)
            flow.set_min_children_per_line(2)
            flow.set_row_spacing(12)
            flow.set_column_spacing(8)
            flow.set_valign(Gtk.Align.START)
            for badge in result:
                flow.insert(self._make_badge_tile(badge, generation), -1)
            self._badges_body.append(flow)

        self._api_pool.submit(lambda: api.fetch_game_badges(universe_id), done)

    def _make_badge_tile(self, badge, generation):
        tile = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        tile.set_size_request(128, -1)
        tile.set_tooltip_text(badge["name"])
        frame = Gtk.Overlay()
        frame.add_css_class("badge-frame")
        frame.set_overflow(Gtk.Overflow.HIDDEN)
        frame.set_size_request(64, 64)
        frame.set_halign(Gtk.Align.CENTER)
        placeholder = Gtk.Image.new_from_icon_name("insert-image-symbolic")
        placeholder.set_pixel_size(24)
        placeholder.set_halign(Gtk.Align.CENTER)
        placeholder.set_valign(Gtk.Align.CENTER)
        placeholder.add_css_class("dim-label")
        frame.set_child(placeholder)
        picture = Gtk.Picture()
        picture.set_content_fit(Gtk.ContentFit.COVER)
        picture.set_can_shrink(True)
        picture.set_halign(Gtk.Align.FILL)
        picture.set_valign(Gtk.Align.FILL)
        picture.set_hexpand(True)
        picture.set_vexpand(True)
        frame.add_overlay(picture)
        frame.set_measure_overlay(picture, False)
        tile.append(frame)

        name = Gtk.Label(label=badge["name"])
        name.set_xalign(0.5)
        name.set_justify(Gtk.Justification.CENTER)
        name.set_wrap(True)
        name.set_wrap_mode(Pango.WrapMode.WORD_CHAR)
        name.set_lines(2)
        name.set_ellipsize(Pango.EllipsizeMode.END)
        tile.append(name)
        if badge.get("awarded"):
            awarded = Gtk.Label(label=f"{api.format_count(badge['awarded'])} awarded")
            awarded.set_xalign(0.5)
            awarded.set_ellipsize(Pango.EllipsizeMode.END)
            awarded.add_css_class("dim-label")
            tile.append(awarded)

        url = badge.get("icon_url")
        if url:

            def apply(texture, picture=picture, placeholder=placeholder):
                picture.set_paintable(texture)
                placeholder.set_visible(False)

            fetch_texture(
                self._thumb_pool,
                url,
                apply,
                lambda: generation == self._generation,
            )
        return tile

    def _setup_places_page(self, details, generation):
        if self._places_page is None:
            return
        self._clear_box(self._places_page)
        heading = Gtk.Label(label="Places")
        heading.set_xalign(0.0)
        heading.add_css_class("heading")
        self._places_page.append(heading)
        self._places_body = Gtk.Box(
            orientation=Gtk.Orientation.VERTICAL, spacing=10
        )
        self._places_page.append(self._places_body)
        self._load_places(details, generation)

    def _load_places(self, details, generation):
        universe_id = details.get("universe_id")
        if universe_id is None or self._places_body is None:
            return
        self._places_load_id += 1
        load_id = self._places_load_id
        self._clear_box(self._places_body)
        loading = Gtk.Label(label="Loading places…")
        loading.set_xalign(0.0)
        loading.add_css_class("dim-label")
        self._places_body.append(loading)

        def done(result):
            if generation != self._generation or load_id != self._places_load_id:
                return
            if self._places_body is None:
                return
            self._clear_box(self._places_body)
            if isinstance(result, Exception):
                print(f"roblox-launcher: places: {result}", file=sys.stderr)
                if self._places_stack_page is not None:
                    self._places_stack_page.set_visible(True)
                label = Gtk.Label(label="Could not load places.")
                label.set_xalign(0.0)
                label.add_css_class("dim-label")
                self._places_body.append(label)
                retry = Gtk.Button(label="Try Again")
                retry.add_css_class("pill")
                retry.set_halign(Gtk.Align.START)
                retry.connect(
                    "clicked",
                    lambda _button: self._load_places(details, generation),
                )
                self._places_body.append(retry)
                return
            places = list(result or [])
            if len(places) <= 1:
                if self._places_stack_page is not None:
                    self._places_stack_page.set_visible(False)
                if self._tab == "places" and self._view_stack is not None:
                    self._tab = "overview"
                    self._view_stack.set_visible_child_name("overview")
                return
            if self._places_stack_page is not None:
                self._places_stack_page.set_visible(True)
            count = Gtk.Label(label=f"{len(places)} places")
            count.set_xalign(0.0)
            count.add_css_class("dim-label")
            self._places_body.append(count)
            listbox = Gtk.ListBox()
            listbox.add_css_class("boxed-list")
            listbox.set_selection_mode(Gtk.SelectionMode.NONE)
            listbox.set_valign(Gtk.Align.START)
            main_place = details.get("place_id")
            for place in places:
                row = Gtk.ListBoxRow()
                row.set_activatable(False)
                row.set_selectable(False)
                inner = Gtk.Box(
                    orientation=Gtk.Orientation.HORIZONTAL, spacing=10
                )
                inner.set_margin_top(8)
                inner.set_margin_bottom(8)
                inner.set_margin_start(12)
                inner.set_margin_end(12)
                texts = Gtk.Box(
                    orientation=Gtk.Orientation.VERTICAL, spacing=1
                )
                texts.set_hexpand(True)
                texts.set_valign(Gtk.Align.CENTER)
                title = Gtk.Label(label=place["name"])
                title.set_xalign(0.0)
                title.set_ellipsize(Pango.EllipsizeMode.END)
                title.set_tooltip_text(place["name"])
                title.add_css_class("row-title")
                texts.append(title)
                subtitle = Gtk.Label(
                    label="Main place"
                    if place["id"] == main_place
                    else "Subplace"
                )
                subtitle.set_xalign(0.0)
                subtitle.add_css_class("dim-label")
                texts.append(subtitle)
                inner.append(texts)
                play = Gtk.Button(label="Play")
                play.add_css_class("pill")
                play.set_valign(Gtk.Align.CENTER)
                play.set_tooltip_text(
                    f"Play {place['name']} in Nightcap"
                )
                play.connect(
                    "clicked",
                    lambda _button, place_id=place["id"]: self._on_play(place_id),
                )
                inner.append(play)
                row.set_child(inner)
                listbox.append(row)
            self._places_body.append(listbox)

        self._api_pool.submit(lambda: api.fetch_game_places(universe_id), done)


class FriendsView(Gtk.Box):
    def __init__(
        self, api_pool, thumb_pool, on_join, on_message=None, on_profile=None
    ):
        super().__init__(orientation=Gtk.Orientation.VERTICAL)
        self.set_hexpand(True)
        self.set_vexpand(True)
        self._api_pool = api_pool
        self._thumb_pool = thumb_pool
        self._on_join = on_join
        self._on_message = on_message
        self._on_profile = on_profile
        self._generation = 0
        self._retry = None
        self._avatars = {}
        self._friends = []
        self._filter = "all"
        self._filter_buttons = {}
        self._filter_handlers = {}
        self._filter_counts = {}

        self._stack = Gtk.Stack()
        self._stack.set_transition_type(Gtk.StackTransitionType.CROSSFADE)
        self._stack.set_hexpand(True)
        self._stack.set_vexpand(True)
        self.append(self._stack)

        loading = Adw.StatusPage(
            title="Loading friends…",
            description="Fetching friends and online status from Roblox.",
        )
        spinner = Adw.Spinner()
        spinner.set_size_request(32, 32)
        loading.set_child(spinner)
        self._stack.add_named(loading, "loading")

        error = Adw.StatusPage(
            icon_name="dialog-warning-symbolic",
            title="Could not load friends",
            description="Check your connection and try again.",
        )
        retry_button = Gtk.Button(label="Try Again")
        retry_button.add_css_class("pill")
        retry_button.add_css_class("suggested-action")
        retry_button.set_halign(Gtk.Align.CENTER)
        retry_button.connect("clicked", self._on_retry_clicked)
        error.set_child(retry_button)
        self._stack.add_named(error, "error")

        self._empty = Adw.StatusPage(
            icon_name="emoji-people-symbolic",
            title="No friends yet",
            description="Add friends on Roblox to see them here.",
        )
        self._stack.add_named(self._empty, "empty")

        scroller = Gtk.ScrolledWindow()
        scroller.set_hexpand(True)
        scroller.set_vexpand(True)
        scroller.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        clamp = Adw.Clamp(maximum_size=840, tightening_threshold=760)
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        box.set_margin_top(18)
        box.set_margin_bottom(24)
        box.set_margin_start(18)
        box.set_margin_end(18)
        heading_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        heading_box.set_hexpand(True)
        heading = Gtk.Label(label="Friends")
        heading.set_xalign(0.0)
        heading.add_css_class("title-2")
        heading_box.append(heading)
        self._summary = Gtk.Label(label="")
        self._summary.set_xalign(0.0)
        self._summary.add_css_class("dim-label")
        heading_box.append(self._summary)
        header_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
        header_row.set_margin_bottom(12)
        header_row.append(heading_box)
        sort_label = Gtk.Label(label="Sort by")
        sort_label.add_css_class("dim-label")
        sort_label.set_valign(Gtk.Align.END)
        header_row.append(sort_label)
        self._sort_dropdown = Gtk.DropDown.new_from_strings(
            ["Status", "Name A–Z", "Last seen"]
        )
        self._sort_dropdown.set_selected(0)
        self._sort_dropdown.set_valign(Gtk.Align.END)
        self._sort_dropdown.set_tooltip_text("Sort friends")
        self._sort_dropdown.connect("notify::selected", self._on_sort_changed)
        header_row.append(self._sort_dropdown)
        box.append(header_row)

        filter_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        filter_row.set_homogeneous(True)
        filter_row.set_margin_bottom(12)
        for key, label in (
            ("all", "All"),
            ("ingame", "In game"),
            ("online", "Online"),
            ("offline", "Offline"),
        ):
            button = Gtk.ToggleButton()
            button.add_css_class("friend-filter")
            button.set_hexpand(True)
            button.set_tooltip_text(f"Show {label.lower()} friends")
            inner = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=6)
            inner.set_halign(Gtk.Align.CENTER)
            count = Gtk.Label(label="0")
            count.add_css_class("friend-stat-count")
            inner.append(count)
            inner.append(Gtk.Label(label=label))
            button.set_child(inner)
            handler = button.connect("toggled", self._on_filter_toggled, key)
            filter_row.append(button)
            self._filter_buttons[key] = button
            self._filter_handlers[key] = handler
            self._filter_counts[key] = count
        box.append(filter_row)
        self._flow = Gtk.FlowBox()
        self._flow.set_selection_mode(Gtk.SelectionMode.NONE)
        self._flow.set_homogeneous(True)
        self._flow.set_max_children_per_line(3)
        self._flow.set_min_children_per_line(1)
        self._flow.set_row_spacing(10)
        self._flow.set_column_spacing(10)
        self._flow.set_hexpand(True)
        self._flow.set_halign(Gtk.Align.FILL)
        self._flow.set_valign(Gtk.Align.START)
        box.append(self._flow)
        clamp.set_child(box)
        scroller.set_child(clamp)
        self._stack.add_named(scroller, "content")
        self._filter_buttons["all"].set_active(True)

    def show_loading(self, retry=None):
        self._generation += 1
        self._retry = retry
        self._stack.set_visible_child_name("loading")

    def load(self, fetch, retry=None, on_friends=None):
        self.show_loading(retry)
        generation = self._generation

        def done(result):
            if generation != self._generation:
                return
            if isinstance(result, StaleRequest):
                return
            if isinstance(result, Exception):
                print(f"roblox-launcher: friends: {result}", file=sys.stderr)
                self._stack.set_visible_child_name("error")
                return
            if on_friends is not None:
                on_friends(result)
            self.set_friends(result)

        self._api_pool.submit(fetch, done)

    def _on_retry_clicked(self, _button):
        if self._retry is not None:
            self._retry()

    def set_friends(self, friends):
        self._friends = list(friends or [])
        self._render_friends()

    def _on_sort_changed(self, _dropdown, _pspec):
        self._render_friends()

    def _on_filter_toggled(self, button, key):
        if not button.get_active():
            if self._filter == key:
                handler = self._filter_handlers[key]
                button.handler_block(handler)
                button.set_active(True)
                button.handler_unblock(handler)
            return
        self._filter = key
        for other_key, other in self._filter_buttons.items():
            if other_key == key:
                continue
            handler = self._filter_handlers[other_key]
            other.handler_block(handler)
            other.set_active(False)
            other.handler_unblock(handler)
        self._render_friends()

    def _sorted_friends(self):
        friends = list(self._friends)
        index = self._sort_dropdown.get_selected() if self._sort_dropdown else 0
        if index == 1:
            friends.sort(
                key=lambda friend: (
                    friend.get("display_name") or friend.get("name") or ""
                ).lower()
            )
        elif index == 2:

            def last_seen_key(friend):
                presence = friend.get("presence") or {}
                ptype = presence.get("type", 0)
                stamp = _parse_utc(presence.get("last_online"))
                seconds = stamp.timestamp() if stamp is not None else 0.0
                return (api.presence_rank(ptype), -seconds)

            friends.sort(key=last_seen_key)
        else:
            friends.sort(
                key=lambda friend: (
                    api.presence_rank(
                        (friend.get("presence") or {}).get("type", 0)
                    ),
                    (
                        friend.get("display_name") or friend.get("name") or ""
                    ).lower(),
                )
            )
        return friends

    def _render_friends(self):
        self._generation += 1
        generation = self._generation
        child = self._flow.get_first_child()
        while child is not None:
            next_child = child.get_next_sibling()
            self._flow.remove(child)
            child = next_child
        self._avatars = {}
        all_friends = self._sorted_friends()
        if not all_friends:
            self._summary.set_text("")
            for label in self._filter_counts.values():
                label.set_text("0")
            self._empty.set_title("No friends yet")
            self._empty.set_description(
                "Add friends on Roblox to see them here."
            )
            self._stack.set_visible_child_name("empty")
            return
        in_game = sum(
            1
            for friend in all_friends
            if (friend.get("presence") or {}).get("type") == 2
        )
        online = sum(
            1
            for friend in all_friends
            if (friend.get("presence") or {}).get("type") in (1, 3)
        )
        offline = len(all_friends) - in_game - online
        counts = {
            "all": len(all_friends),
            "ingame": in_game,
            "online": online,
            "offline": offline,
        }
        for key, label in self._filter_counts.items():
            label.set_text(str(counts.get(key, 0)))
        parts = [
            f"{len(all_friends)} friend"
            + ("" if len(all_friends) == 1 else "s")
        ]
        if in_game:
            parts.append(f"{in_game} in game")
        if online:
            parts.append(f"{online} online")
        if offline:
            parts.append(f"{offline} offline")
        self._summary.set_text("  ·  ".join(parts))
        friends = all_friends
        if self._filter == "ingame":
            friends = [
                friend
                for friend in friends
                if (friend.get("presence") or {}).get("type") == 2
            ]
        elif self._filter == "online":
            friends = [
                friend
                for friend in friends
                if (friend.get("presence") or {}).get("type") in (1, 3)
            ]
        elif self._filter == "offline":
            friends = [
                friend
                for friend in friends
                if (friend.get("presence") or {}).get("type")
                not in (1, 2, 3)
            ]
        if not friends:
            self._empty.set_title("No friends here")
            descriptions = {
                "ingame": "No friends are in a game right now.",
                "online": "No friends are online right now.",
                "offline": "All your friends are online or in a game.",
            }
            self._empty.set_description(
                descriptions.get(self._filter, "No friends match this filter.")
            )
            self._stack.set_visible_child_name("empty")
            return
        for friend in friends:
            try:
                avatar, card = self._make_card(friend)
            except Exception as error:
                print(f"roblox-launcher: friend card: {error}", file=sys.stderr)
                continue
            self._flow.insert(card, -1)
            friend_id = friend.get("id")
            if friend_id is not None:
                self._avatars[friend_id] = avatar
        if not self._avatars:
            self._stack.set_visible_child_name("error")
            return
        self._stack.set_visible_child_name("content")
        user_ids = list(self._avatars)
        if not user_ids:
            return

        def got_urls(result):
            if generation != self._generation or isinstance(result, Exception):
                return
            for user_id, url in result.items():
                avatar = self._avatars.get(user_id)
                if avatar is None:
                    continue
                fetch_texture(
                    self._thumb_pool,
                    url,
                    avatar.set_custom_image,
                    lambda: generation == self._generation,
                )

        self._api_pool.submit(lambda: api.fetch_headshot_urls(user_ids), got_urls)

    def _make_card(self, friend):
        name = friend.get("display_name") or friend.get("name") or "Roblox user"
        username = friend.get("name") or "unknown"
        presence = friend.get("presence") or {}
        presence_type = presence.get("type", 0)
        location = presence.get("location") or "a game"

        card = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        card.add_css_class("card")
        card.set_size_request(252, -1)
        card.set_hexpand(True)
        inner = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        inner.set_margin_top(12)
        inner.set_margin_bottom(12)
        inner.set_margin_start(12)
        inner.set_margin_end(12)
        card.append(inner)

        top = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        avatar = Adw.Avatar.new(48, name, True)
        avatar_wrap = Gtk.Overlay()
        avatar_wrap.set_child(avatar)
        avatar_dot = Gtk.Box()
        avatar_dot.set_size_request(12, 12)
        avatar_dot.add_css_class("friend-dot")
        if presence_type in (1, 2, 3):
            avatar_dot.add_css_class("friend-dot-online")
        avatar_dot.set_halign(Gtk.Align.END)
        avatar_dot.set_valign(Gtk.Align.END)
        avatar_dot.set_margin_end(1)
        avatar_dot.set_margin_bottom(1)
        avatar_wrap.add_overlay(avatar_dot)
        texts = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        texts.set_hexpand(True)
        texts.set_valign(Gtk.Align.CENTER)
        display = Gtk.Label(label=name)
        display.set_xalign(0.0)
        display.set_ellipsize(Pango.EllipsizeMode.END)
        display.set_max_width_chars(16)
        display.set_tooltip_text(name)
        display.add_css_class("friend-name")
        texts.append(display)
        username_label = Gtk.Label(label="@" + username)
        username_label.set_xalign(0.0)
        username_label.set_ellipsize(Pango.EllipsizeMode.END)
        username_label.set_max_width_chars(16)
        username_label.set_tooltip_text("@" + username)
        username_label.add_css_class("dim-label")
        texts.append(username_label)
        if self._on_profile is not None:
            profile = Gtk.Button()
            profile.add_css_class("flat")
            profile.add_css_class("friend-profile")
            profile.set_tooltip_text(f"View {name}'s profile")
            profile.set_hexpand(True)
            profile.connect(
                "clicked",
                lambda _button, friend_id=friend["id"], friend_name=name: self._on_profile(
                    friend_id, friend_name
                ),
            )
            profile_inner = Gtk.Box(
                orientation=Gtk.Orientation.HORIZONTAL, spacing=10
            )
            profile_inner.append(avatar_wrap)
            profile_inner.append(texts)
            profile.set_child(profile_inner)
            top.append(profile)
        else:
            top.append(avatar_wrap)
            top.append(texts)
        if self._on_message is not None:
            message = Gtk.Button()
            message.set_child(Gtk.Image.new_from_icon_name("mail-unread-symbolic"))
            message.set_tooltip_text(f"Message {name}")
            message.add_css_class("flat")
            message.set_valign(Gtk.Align.CENTER)
            message.connect(
                "clicked",
                lambda _button, friend_id=friend["id"], friend_name=name: self._on_message(
                    friend_id, friend_name
                ),
            )
            top.append(message)
        inner.append(top)

        if presence_type == 2:
            status_text = f"Playing {location}"
            status_class = "success"
        elif presence_type == 3:
            status_text = "In Studio"
            status_class = "success"
        elif presence_type == 1:
            status_text = "Online"
            status_class = "success"
        else:
            status_text = "Offline"
            status_class = "dim-label"
        bottom = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        status_box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=6)
        status_box.set_hexpand(True)
        status_dot = Gtk.Box()
        status_dot.set_size_request(9, 9)
        status_dot.set_valign(Gtk.Align.CENTER)
        status_dot.add_css_class("friend-dot")
        if presence_type in (1, 2, 3):
            status_dot.add_css_class("friend-dot-online")
        status_box.append(status_dot)
        status = Gtk.Label(label=status_text)
        status.set_xalign(0.0)
        status.set_hexpand(True)
        status.set_ellipsize(Pango.EllipsizeMode.END)
        status.set_tooltip_text(status_text)
        status.add_css_class(status_class)
        status_box.append(status)
        bottom.append(status_box)
        inner.append(bottom)

        place_id = presence.get("place_id")
        game_id = presence.get("game_id")
        if presence_type == 2 and place_id is not None and game_id:
            join = Gtk.Button()
            join.add_css_class("pill")
            join.set_valign(Gtk.Align.CENTER)
            join.set_tooltip_text(f"Join {name} in {location}")
            join_inner = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=5)
            join_icon = Gtk.Image.new_from_icon_name(
                "media-playback-start-symbolic"
            )
            join_icon.set_pixel_size(12)
            join_inner.append(join_icon)
            join_inner.append(Gtk.Label(label="Join"))
            join.set_child(join_inner)
            join.connect(
                "clicked",
                lambda _button, place=place_id, game=game_id: self._on_join(place, game),
            )
            bottom.append(join)

        meta_parts = []
        since = format_profile_date(friend.get("friends_since"))
        if since:
            meta_parts.append(f"Friends since {since}")
        mutual = friend.get("mutual_friends")
        if isinstance(mutual, int) and not isinstance(mutual, bool) and mutual > 0:
            meta_parts.append(
                f"{mutual} mutual friend" + ("" if mutual == 1 else "s")
            )
        if presence_type == 0:
            seen = format_relative_time(presence.get("last_online"))
            if seen:
                meta_parts.append(f"Last seen {seen}")
        if meta_parts:
            meta_text = "  ·  ".join(meta_parts)
            meta = Gtk.Label(label=meta_text)
            meta.set_xalign(0.0)
            meta.set_ellipsize(Pango.EllipsizeMode.END)
            meta.set_max_width_chars(30)
            meta.set_hexpand(True)
            meta.set_tooltip_text(meta_text)
            meta.add_css_class("dim-label")
            inner.append(meta)

        child = Gtk.FlowBoxChild()
        child.set_child(card)
        child.set_focusable(False)
        return avatar, child


class RecentServersView(Gtk.Box):
    def __init__(self, api_pool, thumb_pool, get_cookie, on_rejoin, on_play_place):
        super().__init__(orientation=Gtk.Orientation.VERTICAL)
        self.set_hexpand(True)
        self.set_vexpand(True)
        self._api_pool = api_pool
        self._thumb_pool = thumb_pool
        self._get_cookie = get_cookie
        self._on_rejoin = on_rejoin
        self._on_play_place = on_play_place
        self._generation = 0
        self._entries = []
        self._rows = []

        self._stack = Gtk.Stack()
        self._stack.set_transition_type(Gtk.StackTransitionType.CROSSFADE)
        self._stack.set_hexpand(True)
        self._stack.set_vexpand(True)
        self.append(self._stack)

        empty = Adw.StatusPage(
            icon_name="network-server-symbolic",
            title="No recent servers",
            description="Servers you join from this launcher show up here.",
        )
        self._stack.add_named(empty, "empty")

        scroller = Gtk.ScrolledWindow()
        scroller.set_hexpand(True)
        scroller.set_vexpand(True)
        scroller.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        clamp = Adw.Clamp(maximum_size=840, tightening_threshold=760)
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=12)
        box.set_margin_top(18)
        box.set_margin_bottom(24)
        box.set_margin_start(18)
        box.set_margin_end(18)
        header = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        titles = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        titles.set_hexpand(True)
        heading = Gtk.Label(label="Recent Servers")
        heading.set_xalign(0.0)
        heading.add_css_class("title-2")
        titles.append(heading)
        subtitle = Gtk.Label(
            label=(
                "Servers you joined from this launcher. Rejoin a server, or "
                "play the game again if it has closed."
            )
        )
        subtitle.set_xalign(0.0)
        subtitle.set_wrap(True)
        subtitle.set_max_width_chars(60)
        subtitle.add_css_class("dim-label")
        titles.append(subtitle)
        header.append(titles)
        check_again = Gtk.Button(label="Check Again")
        check_again.set_valign(Gtk.Align.CENTER)
        check_again.add_css_class("flat")
        check_again.set_tooltip_text(
            "Check again if these servers are still running"
        )
        check_again.connect("clicked", lambda _button: self.refresh())
        header.append(check_again)
        clear = Gtk.Button(label="Clear")
        clear.set_valign(Gtk.Align.CENTER)
        clear.add_css_class("flat")
        clear.set_tooltip_text("Clear recent server history")
        clear.connect("clicked", self._on_clear_clicked)
        header.append(clear)
        box.append(header)
        self._list = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=10)
        box.append(self._list)
        clamp.set_child(box)
        scroller.set_child(clamp)
        self._stack.add_named(scroller, "content")
        self._stack.set_visible_child_name("empty")

    def refresh(self):
        self._generation += 1
        generation = self._generation
        try:
            entries = api.load_recent_servers()
        except Exception as error:
            print(f"roblox-launcher: recent servers: {error}", file=sys.stderr)
            entries = []
        self._entries = entries
        self._rows = []
        child = self._list.get_first_child()
        while child is not None:
            next_child = child.get_next_sibling()
            self._list.remove(child)
            child = next_child
        if not entries:
            self._stack.set_visible_child_name("empty")
            return
        cookie = self._get_cookie() if self._get_cookie is not None else None
        self._stack.set_visible_child_name("content")
        for entry in entries:
            row = self._make_row(entry, bool(cookie))
            self._rows.append(row)
            self._list.append(row["widget"])
        self._api_pool.submit(
            lambda entries=entries: self._fetch_meta(entries),
            lambda result, generation=generation: self._apply_meta(
                generation, result
            ),
        )
        if cookie:
            self._start_checks(generation, cookie, entries)
        else:
            for row in self._rows:
                self._set_row_status(row, None, signed_in=False)

    def _fetch_meta(self, entries):
        games = api.fetch_recent_server_games(entries)
        universes = []
        for info in games.values():
            if not isinstance(info, dict):
                continue
            universe_id = info.get("universe_id")
            if universe_id is not None and universe_id not in universes:
                universes.append(universe_id)
        urls = api.fetch_thumbnail_urls(universes) if universes else {}
        return games, urls

    def _start_checks(self, generation, cookie, entries):
        def work():
            for index, entry in enumerate(entries):
                if generation != self._generation:
                    return
                try:
                    result = api.check_server_alive(
                        cookie, entry["place_id"], entry["job_id"]
                    )
                except Exception as error:
                    print(
                        f"roblox-launcher: server check: {error}",
                        file=sys.stderr,
                    )
                    result = None
                GLib.idle_add(self._apply_check, generation, index, result)

        self._api_pool.submit(work, lambda _result: None)

    def _apply_check(self, generation, index, result):
        if generation != self._generation:
            return GLib.SOURCE_REMOVE
        if index < len(self._rows):
            self._set_row_status(self._rows[index], result, signed_in=True)
        return GLib.SOURCE_REMOVE

    def _apply_meta(self, generation, result):
        if generation != self._generation:
            return
        if isinstance(result, Exception):
            print(f"roblox-launcher: recent games: {result}", file=sys.stderr)
            return
        games, urls = result
        for row in self._rows:
            entry = row["entry"]
            info = games.get(entry["place_id"]) if isinstance(games, dict) else None
            if not isinstance(info, dict):
                continue
            name = info.get("name")
            if isinstance(name, str) and name.strip():
                row["name"].set_text(name.strip())
                row["name"].set_tooltip_text(name.strip())
            universe_id = info.get("universe_id") or row.get("universe_id")
            row["universe_id"] = universe_id
            url = urls.get(universe_id) if universe_id is not None else None
            if not url:
                continue
            picture = row["picture"]
            placeholder = row["placeholder"]

            def apply(
                texture,
                picture=picture,
                placeholder=placeholder,
                generation=generation,
            ):
                if generation != self._generation:
                    return
                picture.set_paintable(texture)
                placeholder.set_visible(False)

            fetch_texture(
                self._thumb_pool,
                url,
                apply,
                lambda generation=generation: generation == self._generation,
            )

    def _make_row(self, entry, signed_in):
        card = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL)
        card.add_css_class("card")
        content = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
        content.set_margin_top(12)
        content.set_margin_bottom(12)
        content.set_margin_start(12)
        content.set_margin_end(12)
        card.append(content)

        thumb = Gtk.Overlay()
        thumb.add_css_class("thumb-frame")
        thumb.set_overflow(Gtk.Overflow.HIDDEN)
        thumb.set_size_request(128, 72)
        thumb.set_valign(Gtk.Align.CENTER)
        placeholder = Gtk.Image.new_from_icon_name("insert-image-symbolic")
        placeholder.set_pixel_size(24)
        placeholder.add_css_class("dim-label")
        placeholder.set_halign(Gtk.Align.CENTER)
        placeholder.set_valign(Gtk.Align.CENTER)
        thumb.set_child(placeholder)
        picture = Gtk.Picture()
        picture.set_content_fit(Gtk.ContentFit.COVER)
        picture.set_can_shrink(True)
        picture.set_hexpand(True)
        picture.set_vexpand(True)
        picture.set_halign(Gtk.Align.FILL)
        picture.set_valign(Gtk.Align.FILL)
        thumb.add_overlay(picture)
        thumb.set_measure_overlay(picture, False)
        content.append(thumb)

        texts = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=3)
        texts.set_hexpand(True)
        texts.set_valign(Gtk.Align.CENTER)
        initial_name = entry.get("name") or f"Game {entry['place_id']}"
        name_label = Gtk.Label(label=initial_name)
        name_label.set_xalign(0.0)
        name_label.set_ellipsize(Pango.EllipsizeMode.END)
        name_label.set_tooltip_text(initial_name)
        name_label.add_css_class("friend-name")
        texts.append(name_label)

        joined = ""
        stamp = entry.get("last_played")
        if (
            isinstance(stamp, (int, float))
            and not isinstance(stamp, bool)
            and stamp > 0
        ):
            joined = format_relative_time(
                datetime.fromtimestamp(
                    float(stamp), tz=timezone.utc
                ).isoformat()
            )
        job_id = entry["job_id"]
        job_label = job_id if len(job_id) <= 12 else job_id[:8] + "…"
        meta_parts = []
        if joined:
            meta_parts.append(f"Last joined {joined}")
        meta_parts.append(f"Server {job_label}")
        meta = Gtk.Label(label="  ·  ".join(meta_parts))
        meta.set_xalign(0.0)
        meta.set_ellipsize(Pango.EllipsizeMode.END)
        meta.add_css_class("dim-label")
        meta.set_tooltip_text(f"Server {job_id}")
        texts.append(meta)

        status_box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=6)
        status_dot = Gtk.Box()
        status_dot.set_size_request(8, 8)
        status_dot.set_valign(Gtk.Align.CENTER)
        status_dot.add_css_class("friend-dot")
        status_box.append(status_dot)
        status_label = Gtk.Label(label="")
        status_label.set_xalign(0.0)
        status_label.set_ellipsize(Pango.EllipsizeMode.END)
        status_label.set_max_width_chars(24)
        status_box.append(status_label)
        texts.append(status_box)
        content.append(texts)

        button = Gtk.Button(label="Rejoin")
        button.add_css_class("pill")
        button.add_css_class("suggested-action")
        button.set_valign(Gtk.Align.CENTER)
        content.append(button)

        row = {
            "widget": card,
            "entry": entry,
            "name": name_label,
            "picture": picture,
            "placeholder": placeholder,
            "status_label": status_label,
            "status_dot": status_dot,
            "button": button,
            "alive": None,
            "signed_in": signed_in,
            "universe_id": entry.get("universe_id"),
        }
        button.connect("clicked", self._on_rejoin_clicked, row)
        self._set_row_status(row, None, signed_in=signed_in, checking=signed_in)
        return row

    def _set_row_status(self, row, alive, signed_in, checking=False):
        row["alive"] = alive
        row["signed_in"] = signed_in
        label = row["status_label"]
        dot = row["status_dot"]
        button = row["button"]
        for css in ("success", "dim-label", "error"):
            label.remove_css_class(css)
        if alive:
            dot.add_css_class("friend-dot-online")
        else:
            dot.remove_css_class("friend-dot-online")
        if checking:
            label.set_text("Checking if this server is still running…")
            label.add_css_class("dim-label")
            label.set_tooltip_text(
                "Asking Roblox if this server is still running"
            )
            button.set_label("Rejoin")
            button.set_tooltip_text("Join this same server again")
            return
        if alive is True:
            label.set_text("Server is running")
            label.add_css_class("success")
            label.set_tooltip_text("Roblox says this server is still open.")
            button.set_label("Rejoin")
            button.set_tooltip_text("Join this same server again")
        elif alive is False:
            label.set_text("Server has closed")
            label.add_css_class("dim-label")
            label.set_tooltip_text(
                "Roblox says this server has closed. Play again to start a new server."
            )
            button.set_label("Play Again")
            button.set_tooltip_text("Start a new server in this game")
        elif signed_in:
            label.set_text("Could not check if this server is running")
            label.add_css_class("dim-label")
            label.set_tooltip_text(
                "Rejoin still tries this server. Roblox may start another server if it has closed."
            )
            button.set_label("Rejoin")
            button.set_tooltip_text("Join this same server again")
        else:
            label.set_text("Sign in to check if this server is running")
            label.add_css_class("dim-label")
            label.set_tooltip_text(
                "Rejoin still tries this server. Roblox may start another server if it has closed."
            )
            button.set_label("Rejoin")
            button.set_tooltip_text("Join this same server again")

    def _on_rejoin_clicked(self, _button, row):
        entry = row["entry"]
        if row.get("alive") is False:
            self._on_play_place(entry["place_id"])
        else:
            self._on_rejoin(
                entry["place_id"], entry["job_id"], entry.get("access_code")
            )

    def _on_clear_clicked(self, _button):
        dialog = Adw.AlertDialog(
            heading="Clear recent servers?",
            body="This removes the saved server history on this computer.",
        )
        dialog.add_response("cancel", "Cancel")
        dialog.add_response("clear", "Clear")
        dialog.set_response_appearance(
            "clear", Adw.ResponseAppearance.DESTRUCTIVE
        )
        dialog.set_close_response("cancel")
        dialog.connect("response", self._on_clear_response)
        parent = self.get_root()
        if parent is not None:
            dialog.present(parent)
        else:
            self._clear_history()

    def _on_clear_response(self, _dialog, response):
        if response == "clear":
            self._clear_history()

    def _clear_history(self):
        try:
            api.clear_recent_servers()
        except OSError as error:
            print(f"roblox-launcher: clear recent: {error}", file=sys.stderr)
            return
        self.refresh()


class MessagesView(Gtk.Box):
    def __init__(
        self,
        api_pool,
        thumb_pool,
        guard,
        on_new_message,
        on_profile=None,
        on_back_state=None,
    ):
        super().__init__(orientation=Gtk.Orientation.VERTICAL)
        self.set_hexpand(True)
        self.set_vexpand(True)
        self._api_pool = api_pool
        self._thumb_pool = thumb_pool
        self._guard = guard
        self._on_new_message = on_new_message
        self._on_profile = on_profile
        self._on_back_state = on_back_state
        self._cookie = None
        self._user_id = None
        self._conversations = []
        self._conversations_cursor = None
        self._loaded = False
        self._friends = []
        self._current = None
        self._messages = []
        self._messages_cursor = None
        self._list_generation = 0
        self._thread_generation = 0
        self._open_generation = 0
        self._picker_generation = 0
        self._sending = False
        self._compose_ready = False
        self._pending_friend = None
        self._profile_target = None
        self._avatar_targets = {}
        self._list_body = None
        self._list_status = None
        self._list_more_button = None
        self._thread_body = None
        self._thread_avatar = None
        self._thread_title = None
        self._older_button = None
        self._messages_scroller = None
        self._messages_box = None
        self._message_entry = None
        self._send_button = None
        self._compose_error = None
        self._picker_body = None

        self._stack = Gtk.Stack()
        self._stack.set_transition_type(Gtk.StackTransitionType.CROSSFADE)
        self._stack.set_hexpand(True)
        self._stack.set_vexpand(True)
        self.append(self._stack)

        loading = Adw.StatusPage(
            title="Loading messages…",
            description="Fetching your Roblox conversations.",
        )
        spinner = Adw.Spinner()
        spinner.set_size_request(32, 32)
        loading.set_child(spinner)
        self._stack.add_named(loading, "loading")

        error = Adw.StatusPage(
            icon_name="dialog-warning-symbolic",
            title="Could not load messages",
            description="Check your connection and try again.",
        )
        retry = Gtk.Button(label="Try Again")
        retry.add_css_class("pill")
        retry.add_css_class("suggested-action")
        retry.set_halign(Gtk.Align.CENTER)
        retry.connect("clicked", self._on_retry_clicked)
        error.set_child(retry)
        self._stack.add_named(error, "error")

        empty = Adw.StatusPage(
            icon_name="mail-unread-symbolic",
            title="No conversations yet",
            description="Message a friend to start a chat.",
        )
        new_button = Gtk.Button(label="New Message")
        new_button.add_css_class("pill")
        new_button.add_css_class("suggested-action")
        new_button.set_halign(Gtk.Align.CENTER)
        new_button.connect("clicked", self._on_new_message_clicked)
        empty.set_child(new_button)
        self._stack.add_named(empty, "empty")

        self._inner_stack = Gtk.Stack()
        self._inner_stack.set_transition_type(
            Gtk.StackTransitionType.SLIDE_LEFT_RIGHT
        )
        self._inner_stack.set_hexpand(True)
        self._inner_stack.set_vexpand(True)
        self._stack.add_named(self._inner_stack, "content")

        self._inner_stack.add_named(self._build_list_page(), "list")
        self._inner_stack.add_named(self._build_thread_page(), "thread")
        self._inner_stack.add_named(self._build_picker_page(), "picker")
        self._stack.set_visible_child_name("loading")

    def _build_list_page(self):
        page = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        top = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        top.set_margin_top(12)
        top.set_margin_bottom(6)
        top.set_margin_start(18)
        top.set_margin_end(18)
        new_button = Gtk.Button()
        new_button.add_css_class("pill")
        new_button.set_tooltip_text("Start a new conversation with a friend")
        new_box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=6)
        new_box.append(Gtk.Image.new_from_icon_name("chat-message-new-symbolic"))
        new_box.append(Gtk.Label(label="New Message"))
        new_button.set_child(new_box)
        new_button.connect("clicked", self._on_new_message_clicked)
        top.append(new_button)
        spacer = Gtk.Box()
        spacer.set_hexpand(True)
        top.append(spacer)
        refresh = Gtk.Button()
        refresh.set_child(Gtk.Image.new_from_icon_name("view-refresh-symbolic"))
        refresh.set_tooltip_text("Refresh conversations")
        refresh.add_css_class("flat")
        refresh.connect("clicked", self._on_refresh_list)
        top.append(refresh)
        page.append(top)

        scroller = Gtk.ScrolledWindow()
        scroller.set_hexpand(True)
        scroller.set_vexpand(True)
        scroller.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        clamp = Adw.Clamp(maximum_size=840, tightening_threshold=760)
        box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        box.set_margin_top(6)
        box.set_margin_bottom(24)
        box.set_margin_start(18)
        box.set_margin_end(18)
        self._list_body = box
        clamp.set_child(box)
        scroller.set_child(clamp)
        page.append(scroller)
        return page

    def _build_thread_page(self):
        page = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        top = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        top.set_margin_top(8)
        top.set_margin_bottom(6)
        top.set_margin_start(14)
        top.set_margin_end(14)
        back = Gtk.Button()
        back.set_child(Gtk.Image.new_from_icon_name("go-previous-symbolic"))
        back.set_tooltip_text("Back to conversations")
        back.add_css_class("flat")
        back.connect("clicked", lambda _button: self._show_list())
        top.append(back)
        self._thread_avatar = Adw.Avatar.new(32, "?", True)
        top.append(self._thread_avatar)
        self._thread_title = Gtk.Label(label="Conversation")
        self._thread_title.set_xalign(0.0)
        self._thread_title.set_hexpand(True)
        self._thread_title.set_ellipsize(Pango.EllipsizeMode.END)
        self._thread_title.add_css_class("heading")
        top.append(self._thread_title)
        self._thread_profile_button = Gtk.Button(label="Profile")
        self._thread_profile_button.add_css_class("flat")
        self._thread_profile_button.set_tooltip_text("View profile")
        self._thread_profile_button.set_visible(False)
        self._thread_profile_button.connect(
            "clicked", self._on_thread_profile_clicked
        )
        top.append(self._thread_profile_button)
        refresh = Gtk.Button()
        refresh.set_child(Gtk.Image.new_from_icon_name("view-refresh-symbolic"))
        refresh.set_tooltip_text("Refresh messages")
        refresh.add_css_class("flat")
        refresh.connect("clicked", self._on_refresh_thread)
        top.append(refresh)
        page.append(top)

        self._older_button = Gtk.Button(label="Load Older Messages")
        self._older_button.add_css_class("flat")
        self._older_button.set_halign(Gtk.Align.CENTER)
        self._older_button.set_visible(False)
        self._older_button.connect("clicked", self._on_load_older)
        page.append(self._older_button)

        self._messages_scroller = Gtk.ScrolledWindow()
        self._messages_scroller.set_hexpand(True)
        self._messages_scroller.set_vexpand(True)
        self._messages_scroller.set_policy(
            Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC
        )
        clamp = Adw.Clamp(maximum_size=760, tightening_threshold=700)
        self._messages_box = Gtk.Box(
            orientation=Gtk.Orientation.VERTICAL, spacing=8
        )
        self._messages_box.set_margin_top(8)
        self._messages_box.set_margin_bottom(18)
        self._messages_box.set_margin_start(18)
        self._messages_box.set_margin_end(18)
        clamp.set_child(self._messages_box)
        self._messages_scroller.set_child(clamp)
        page.append(self._messages_scroller)

        compose = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        compose.set_margin_top(8)
        compose.set_margin_bottom(12)
        compose.set_margin_start(18)
        compose.set_margin_end(18)
        entry_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=4)
        entry_box.set_hexpand(True)
        self._message_entry = Gtk.Entry()
        self._message_entry.set_placeholder_text("Write a message")
        self._message_entry.set_max_length(api.MAX_MESSAGE_LENGTH)
        self._message_entry.set_hexpand(True)
        self._message_entry.connect("activate", self._on_send_clicked)
        entry_box.append(self._message_entry)
        self._compose_error = Gtk.Label()
        self._compose_error.set_xalign(0.0)
        self._compose_error.set_wrap(True)
        self._compose_error.set_visible(False)
        self._compose_error.add_css_class("dim-label")
        entry_box.append(self._compose_error)
        compose.append(entry_box)
        self._send_button = Gtk.Button(label="Send")
        self._send_button.add_css_class("pill")
        self._send_button.add_css_class("suggested-action")
        self._send_button.set_valign(Gtk.Align.CENTER)
        self._send_button.connect("clicked", self._on_send_clicked)
        compose.append(self._send_button)
        page.append(compose)
        return page

    def _build_picker_page(self):
        page = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        top = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        top.set_margin_top(8)
        top.set_margin_bottom(6)
        top.set_margin_start(14)
        top.set_margin_end(18)
        back = Gtk.Button()
        back.set_child(Gtk.Image.new_from_icon_name("go-previous-symbolic"))
        back.add_css_class("flat")
        back.set_tooltip_text("Back to conversations")
        back.connect("clicked", lambda _button: self._show_list())
        top.append(back)
        title = Gtk.Label(label="New Message")
        title.set_xalign(0.0)
        title.add_css_class("heading")
        top.append(title)
        page.append(top)
        scroller = Gtk.ScrolledWindow()
        scroller.set_hexpand(True)
        scroller.set_vexpand(True)
        scroller.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        clamp = Adw.Clamp(maximum_size=720, tightening_threshold=680)
        self._picker_body = Gtk.Box(
            orientation=Gtk.Orientation.VERTICAL, spacing=8
        )
        self._picker_body.set_margin_top(6)
        self._picker_body.set_margin_bottom(24)
        self._picker_body.set_margin_start(18)
        self._picker_body.set_margin_end(18)
        clamp.set_child(self._picker_body)
        scroller.set_child(clamp)
        page.append(scroller)
        return page

    def _clear_box(self, box):
        if box is None:
            return
        child = box.get_first_child()
        while child is not None:
            next_child = child.get_next_sibling()
            box.remove(child)
            child = next_child

    def reset(self):
        self._list_generation += 1
        self._thread_generation += 1
        self._open_generation += 1
        self._picker_generation += 1
        self._cookie = None
        self._user_id = None
        self._conversations = []
        self._conversations_cursor = None
        self._loaded = False
        self._friends = []
        self._current = None
        self._messages = []
        self._messages_cursor = None
        self._pending_friend = None
        self._sending = False
        self._compose_ready = False
        self._avatar_targets = {}
        self._clear_box(self._messages_box)
        self._clear_box(self._list_body)
        self._clear_box(self._picker_body)
        self._inner_stack.set_visible_child_name("list")
        self._stack.set_visible_child_name("loading")
        self._notify_back_state()

    def set_friends(self, friends):
        self._friends = list(friends or [])

    def ensure_loaded(self, cookie, user_id):
        if not cookie or user_id is None:
            return
        changed = cookie != self._cookie or user_id != self._user_id
        self._cookie = cookie
        self._user_id = user_id
        if changed:
            self._list_generation += 1
            self._thread_generation += 1
            self._open_generation += 1
            self._loaded = False
            self._conversations = []
            self._conversations_cursor = None
            self._current = None
            self._messages = []
            self._inner_stack.set_visible_child_name("list")
            self._notify_back_state()
        if not self._loaded:
            self._load_conversations()
        elif self._inner_stack.get_visible_child_name() == "list":
            self._render_conversations()

    def reload(self, cookie, user_id):
        if not cookie or user_id is None:
            return
        self._cookie = cookie
        self._user_id = user_id
        if self._inner_stack.get_visible_child_name() == "thread":
            if self._pending_friend is not None:
                self.open_friend(*self._pending_friend)
            elif self._current is not None:
                self._load_thread(reset=True)
        else:
            self._loaded = False
            self._load_conversations()

    def _on_retry_clicked(self, _button):
        if self._cookie and self._user_id is not None:
            self._load_conversations()

    def _notify_back_state(self):
        if self._on_back_state is not None:
            self._on_back_state()

    def can_go_back(self):
        return self._inner_stack.get_visible_child_name() in (
            "thread",
            "picker",
        )

    def go_back(self):
        if not self.can_go_back():
            return False
        self._show_list()
        return True

    def _show_list(self):
        self._current = None
        self._thread_generation += 1
        self._open_generation += 1
        self._inner_stack.set_visible_child_name("list")
        self._notify_back_state()
        if self._cookie and self._user_id is not None and not self._loaded:
            self._load_conversations()
        elif self._conversations:
            self._render_conversations()
            self._stack.set_visible_child_name("content")
        elif self._loaded:
            self._stack.set_visible_child_name("empty")
        else:
            self._stack.set_visible_child_name("empty")

    def _load_conversations(self):
        cookie = self._cookie
        if not cookie or self._user_id is None:
            return
        self._list_generation += 1
        generation = self._list_generation
        in_thread = self._inner_stack.get_visible_child_name() == "thread"
        if not in_thread:
            self._stack.set_visible_child_name("loading")

        def done(result):
            if generation != self._list_generation:
                return
            still_thread = self._inner_stack.get_visible_child_name() == "thread"
            if isinstance(result, Exception):
                if isinstance(result, api.HttpError) and result.status == 401:
                    return
                print(f"roblox-launcher: messages: {result}", file=sys.stderr)
                if not still_thread:
                    self._stack.set_visible_child_name("error")
                return
            conversations, cursor = result
            self._conversations = conversations
            self._conversations_cursor = cursor
            self._loaded = True
            if still_thread:
                return
            self._render_conversations()
            self._stack.set_visible_child_name(
                "content" if conversations else "empty"
            )
            self._inner_stack.set_visible_child_name("list")
            self._notify_back_state()

        self._api_pool.submit(
            self._guard(cookie, lambda: api.fetch_conversations(cookie)), done
        )

    def _render_conversations(self):
        body = self._list_body
        if body is None:
            return
        self._clear_box(body)
        self._avatar_targets = {}
        self._list_status = None
        self._list_more_button = None
        if not self._conversations:
            return
        listbox = Gtk.ListBox()
        listbox.add_css_class("boxed-list")
        listbox.set_selection_mode(Gtk.SelectionMode.NONE)
        rows = {}
        for conversation in self._conversations:
            row = self._make_conversation_row(conversation)
            rows[row] = conversation
            listbox.append(row)
        listbox.connect(
            "row-activated",
            lambda _lb, row, mapping=rows: self._open_conversation(mapping[row])
            if row in mapping
            else None,
        )
        body.append(listbox)
        status = Gtk.Label()
        status.set_xalign(0.0)
        status.add_css_class("dim-label")
        status.set_visible(False)
        self._list_status = status
        body.append(status)
        if self._conversations_cursor:
            more = Gtk.Button(label="Load More Conversations")
            more.add_css_class("pill")
            more.set_halign(Gtk.Align.CENTER)
            more.connect("clicked", self._on_load_more_conversations)
            self._list_more_button = more
            body.append(more)
        self._fetch_list_avatars()

    def _on_load_more_conversations(self, _button):
        cookie = self._cookie
        if not cookie or not self._conversations_cursor:
            return
        if self._list_more_button is not None:
            self._list_more_button.set_sensitive(False)
        generation = self._list_generation
        cursor = self._conversations_cursor

        def done(result):
            if generation != self._list_generation:
                return
            if isinstance(result, Exception):
                if isinstance(result, api.HttpError) and result.status == 401:
                    return
                print(f"roblox-launcher: more messages: {result}", file=sys.stderr)
                if self._list_more_button is not None:
                    self._list_more_button.set_sensitive(True)
                if self._list_status is not None:
                    self._list_status.set_text(
                        "Could not load more conversations. Try again."
                    )
                    self._list_status.set_visible(True)
                return
            more, next_cursor = result
            seen = {conversation["id"] for conversation in self._conversations}
            for conversation in more:
                if conversation["id"] not in seen:
                    seen.add(conversation["id"])
                    self._conversations.append(conversation)
            self._conversations_cursor = next_cursor
            self._render_conversations()

        self._api_pool.submit(
            self._guard(
                cookie, lambda: api.fetch_conversations(cookie, cursor=cursor)
            ),
            done,
        )

    def _make_conversation_row(self, conversation):
        title = self._conversation_title(conversation)
        row = Gtk.ListBoxRow()
        inner = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
        inner.set_margin_top(8)
        inner.set_margin_bottom(8)
        inner.set_margin_start(12)
        inner.set_margin_end(12)
        avatar = Adw.Avatar.new(40, title, True)
        avatar.set_valign(Gtk.Align.CENTER)
        inner.append(avatar)
        other_id = self._conversation_other_id(conversation)
        if other_id is not None:
            self._avatar_targets.setdefault(other_id, []).append(avatar)
        texts = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=1)
        texts.set_hexpand(True)
        texts.set_valign(Gtk.Align.CENTER)
        name_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=6)
        name = Gtk.Label(label=title)
        name.set_xalign(0.0)
        name.set_hexpand(True)
        name.set_ellipsize(Pango.EllipsizeMode.END)
        name.add_css_class("row-title")
        name_row.append(name)
        updated = format_chat_time(conversation.get("updated"))
        if updated:
            time_label = Gtk.Label(label=updated)
            time_label.add_css_class("dim-label")
            time_label.set_valign(Gtk.Align.CENTER)
            name_row.append(time_label)
        texts.append(name_row)
        preview_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=6)
        preview = Gtk.Label(label=self._conversation_preview(conversation))
        preview.set_xalign(0.0)
        preview.set_hexpand(True)
        preview.set_ellipsize(Pango.EllipsizeMode.END)
        preview.add_css_class("dim-label")
        preview_row.append(preview)
        unread = conversation.get("unread", 0)
        if unread:
            pill = Gtk.Label(label=f"{unread} new" if unread < 100 else "99+ new")
            pill.add_css_class("unread-pill")
            pill.set_valign(Gtk.Align.CENTER)
            preview_row.append(pill)
        texts.append(preview_row)
        inner.append(texts)
        row.set_child(inner)
        return row

    def _conversation_preview(self, conversation):
        message = conversation.get("last_message")
        if not message:
            return "No messages yet"
        content = message.get("content") or ""
        if message.get("moderated"):
            return "Filtered message"
        if content.strip():
            if message.get("sender_id") == self._user_id:
                return "You: " + content
            return content
        if message.get("deleted"):
            return "Deleted message"
        return "Message unavailable"

    def _fetch_list_avatars(self):
        user_ids = list(self._avatar_targets)
        if not user_ids:
            return
        generation = self._list_generation

        def got_urls(result):
            if generation != self._list_generation or isinstance(result, Exception):
                return
            for user_id, url in result.items():
                for avatar in self._avatar_targets.get(user_id, []):
                    fetch_texture(
                        self._thumb_pool,
                        url,
                        avatar.set_custom_image,
                        lambda: generation == self._list_generation,
                    )

        self._api_pool.submit(lambda: api.fetch_headshot_urls(user_ids), got_urls)

    def _conversation_other_id(self, conversation):
        for user_id in conversation.get("participants") or []:
            if user_id != self._user_id:
                return user_id
        return None

    def _conversation_title(self, conversation):
        users = conversation.get("users") or {}
        participants = [
            user_id
            for user_id in conversation.get("participants") or []
            if user_id != self._user_id
        ]
        name = conversation.get("name") or ""
        conversation_type = conversation.get("type") or ""
        if name and (conversation_type == "group" or len(participants) != 1):
            return name
        if len(participants) == 1:
            user = users.get(participants[0]) or {}
            return user.get("display_name") or user.get("name") or "Roblox user"
        if len(participants) > 1:
            names = []
            for user_id in participants[:3]:
                user = users.get(user_id) or {}
                names.append(
                    user.get("display_name") or user.get("name") or str(user_id)
                )
            if len(participants) > 3:
                names.append(f"+{len(participants) - 3}")
            return name or ", ".join(names)
        return name or "Conversation"

    def _on_thread_profile_clicked(self, _button):
        if self._on_profile is not None and self._profile_target is not None:
            self._on_profile(*self._profile_target)

    def _set_thread_header(self, conversation, title=None):
        title = title or self._conversation_title(conversation)
        self._thread_title.set_text(title)
        self._thread_title.set_tooltip_text(title)
        self._thread_avatar.set_text(title[:1].upper() if title else "?")
        self._message_entry.set_placeholder_text(f"Message {title}")
        other_id = self._conversation_other_id(conversation)
        others = [
            user_id
            for user_id in conversation.get("participants") or []
            if user_id != self._user_id
        ]
        self._profile_target = None
        if (
            other_id is not None
            and len(others) == 1
            and self._on_profile is not None
        ):
            self._profile_target = (other_id, title)
            self._thread_profile_button.set_visible(True)
            self._thread_profile_button.set_tooltip_text(
                f"View {title}'s profile"
            )
        else:
            self._thread_profile_button.set_visible(False)
        if other_id is None:
            return
        generation = self._open_generation
        avatar = self._thread_avatar

        def got(result):
            if generation != self._open_generation or isinstance(result, Exception):
                return
            url = result.get(other_id)
            if not url:
                return
            fetch_texture(
                self._thumb_pool,
                url,
                avatar.set_custom_image,
                lambda: generation == self._open_generation,
            )

        self._api_pool.submit(lambda: api.fetch_headshot_urls([other_id]), got)

    def _open_conversation(self, conversation):
        self._current = conversation
        self._pending_friend = None
        self._open_generation += 1
        self._messages = []
        self._messages_cursor = None
        self._set_compose_error("")
        self._set_thread_header(conversation)
        self._set_compose_enabled(True)
        self._stack.set_visible_child_name("content")
        self._inner_stack.set_visible_child_name("thread")
        self._notify_back_state()
        self._load_thread(reset=True)
        GLib.idle_add(self._focus_compose)

    def _focus_compose(self):
        if (
            self._message_entry is None
            or not self._compose_ready
            or self._inner_stack.get_visible_child_name() != "thread"
        ):
            return GLib.SOURCE_REMOVE
        self._message_entry.grab_focus()
        self._message_entry.set_position(-1)
        return GLib.SOURCE_REMOVE

    def _load_thread(self, reset=True):
        conversation = self._current
        cookie = self._cookie
        if conversation is None or not cookie:
            return
        if reset:
            self._thread_generation += 1
            self._messages = []
            self._messages_cursor = None
            self._render_thread_placeholder("Loading messages…")
        load_id = self._thread_generation
        conversation_id = conversation["id"]
        cursor = None if reset else self._messages_cursor
        if self._older_button is not None and not reset:
            self._older_button.set_sensitive(False)

        def done(result):
            if load_id != self._thread_generation:
                return
            if self._current is None or self._current.get("id") != conversation_id:
                return
            if isinstance(result, Exception):
                if isinstance(result, api.HttpError) and result.status == 401:
                    return
                print(f"roblox-launcher: chat messages: {result}", file=sys.stderr)
                if reset:
                    self._render_thread_error(
                        "Could not load messages.",
                        retry=lambda: self._load_thread(reset=True),
                    )
                elif self._older_button is not None:
                    self._older_button.set_sensitive(True)
                return
            messages, next_cursor = result
            self._messages_cursor = next_cursor
            if reset:
                self._messages = list(messages)
            else:
                seen = {
                    message["id"]
                    or (message["sender_id"], message["sent"], message["content"])
                    for message in self._messages
                }
                for message in messages:
                    key = message["id"] or (
                        message["sender_id"],
                        message["sent"],
                        message["content"],
                    )
                    if key not in seen:
                        seen.add(key)
                        self._messages.append(message)
            self._messages.sort(key=lambda message: message.get("sent") or "")
            self._render_messages()
            if reset:
                self._scroll_to_bottom()
            elif self._older_button is not None:
                self._older_button.set_sensitive(True)

        self._api_pool.submit(
            self._guard(
                cookie,
                lambda: api.fetch_chat_messages(
                    cookie, conversation_id, cursor=cursor
                ),
            ),
            done,
        )

    def _render_thread_placeholder(self, text):
        self._clear_box(self._messages_box)
        if self._older_button is not None:
            self._older_button.set_visible(False)
        label = Gtk.Label(label=text)
        label.add_css_class("dim-label")
        label.set_halign(Gtk.Align.CENTER)
        label.set_margin_top(24)
        self._messages_box.append(label)

    def _render_thread_error(self, text, retry=None):
        self._clear_box(self._messages_box)
        if self._older_button is not None:
            self._older_button.set_visible(False)
        label = Gtk.Label(label=text)
        label.add_css_class("dim-label")
        label.set_halign(Gtk.Align.CENTER)
        label.set_margin_top(24)
        self._messages_box.append(label)
        if retry is not None:
            button = Gtk.Button(label="Try Again")
            button.add_css_class("pill")
            button.set_halign(Gtk.Align.CENTER)
            button.connect("clicked", lambda _button: retry())
            self._messages_box.append(button)

    def _render_messages(self):
        body = self._messages_box
        if body is None:
            return
        self._clear_box(body)
        if self._older_button is not None:
            self._older_button.set_visible(bool(self._messages_cursor))
            self._older_button.set_sensitive(True)
        if not self._messages:
            label = Gtk.Label(label="No messages yet. Say hello.")
            label.add_css_class("dim-label")
            label.set_halign(Gtk.Align.CENTER)
            label.set_margin_top(24)
            body.append(label)
            return
        for message in self._messages:
            body.append(self._make_message_bubble(message))

    def _make_message_bubble(self, message):
        own = message.get("sender_id") == self._user_id
        line = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL)
        line.set_halign(Gtk.Align.END if own else Gtk.Align.START)
        bubble = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
        bubble.add_css_class("message-bubble")
        bubble.add_css_class("message-own" if own else "message-other")
        content = message.get("content") or ""
        moderated = bool(message.get("moderated"))
        if moderated:
            text = "Message filtered by Roblox"
        elif content.strip():
            text = content
        elif message.get("deleted"):
            text = "Message deleted"
        else:
            text = "Message unavailable"
        meta_parts = []
        if not own:
            meta_parts.append(self._sender_name(message))
        stamp = format_chat_time(message.get("sent"))
        if stamp:
            meta_parts.append(stamp)
        if meta_parts:
            meta = Gtk.Label(label="  ·  ".join(meta_parts))
            meta.set_xalign(0.0)
            meta.add_css_class("dim-label")
            meta.add_css_class("message-meta")
            bubble.append(meta)
        label = Gtk.Label(label=text)
        label.set_xalign(0.0)
        label.set_wrap(True)
        label.set_wrap_mode(Pango.WrapMode.WORD_CHAR)
        label.set_selectable(True)
        label.set_max_width_chars(52)
        if moderated or not content.strip():
            label.add_css_class("dim-label")
        bubble.append(label)
        line.append(bubble)
        return line

    def _sender_name(self, message):
        sender_id = message.get("sender_id")
        conversation = self._current or {}
        user = (conversation.get("users") or {}).get(sender_id) or {}
        return user.get("display_name") or user.get("name") or "User"

    def _scroll_to_bottom(self):
        def scroll():
            if self._messages_scroller is not None:
                adjustment = self._messages_scroller.get_vadjustment()
                adjustment.set_value(
                    max(adjustment.get_upper() - adjustment.get_page_size(), 0)
                )
            return GLib.SOURCE_REMOVE

        GLib.idle_add(scroll)

    def _set_compose_enabled(self, enabled):
        self._compose_ready = enabled
        if self._message_entry is not None:
            self._message_entry.set_sensitive(enabled)
        if self._send_button is not None:
            self._send_button.set_sensitive(enabled and not self._sending)

    def _set_compose_error(self, text):
        if self._compose_error is None:
            return
        self._compose_error.set_text(text)
        self._compose_error.set_visible(bool(text))

    def _on_send_clicked(self, _widget):
        conversation = self._current
        cookie = self._cookie
        if (
            conversation is None
            or not cookie
            or self._sending
            or not self._compose_ready
        ):
            return
        text = self._message_entry.get_text().strip()
        if not text:
            return
        conversation_id = conversation["id"]
        self._sending = True
        self._set_compose_error("")
        self._send_button.set_sensitive(False)
        open_generation = self._open_generation

        def done(result):
            self._sending = False
            if self._send_button is not None:
                self._send_button.set_sensitive(self._compose_ready)
            if open_generation != self._open_generation:
                return
            if isinstance(result, Exception):
                if isinstance(result, api.HttpError) and result.status == 401:
                    return
                print(f"roblox-launcher: send message: {result}", file=sys.stderr)
                if isinstance(result, api.HttpError) and result.status == 429:
                    self._set_compose_error(
                        "Roblox rate-limited messages. Wait a moment."
                    )
                else:
                    self._set_compose_error(
                        "Could not send the message. Try again."
                    )
                return
            message = result
            if message and message.get("moderated"):
                self._set_compose_error(
                    "Roblox filtered that message. Edit it and try again."
                )
                return
            if not message:
                self._set_compose_error(
                    "Could not send the message. Try again."
                )
                return
            if not (message.get("content") or "").strip():
                message["content"] = text
            if not message.get("sender_id"):
                message["sender_id"] = self._user_id
            self._message_entry.set_text("")
            if self._current is not None and self._current.get("id") == conversation_id:
                self._messages.append(message)
                self._messages.sort(key=lambda item: item.get("sent") or "")
                self._render_messages()
                self._scroll_to_bottom()
            self._update_preview(conversation_id, message)

        self._api_pool.submit(
            self._guard(
                cookie,
                lambda: api.send_chat_message(cookie, conversation_id, text),
            ),
            done,
        )

    def _update_preview(self, conversation_id, message):
        updated = message.get("sent") or ""
        for conversation in self._conversations:
            if conversation["id"] == conversation_id:
                conversation["last_message"] = message
                conversation["updated"] = updated or conversation.get("updated") or ""
                conversation["unread"] = 0
                break
        if self._current is not None and self._current.get("id") == conversation_id:
            self._current["last_message"] = message
            self._current["updated"] = updated or self._current.get("updated") or ""
        self._conversations.sort(
            key=lambda conversation: conversation.get("updated") or "",
            reverse=True,
        )

    def _on_refresh_list(self, _button):
        if self._cookie and self._user_id is not None:
            self._loaded = False
            self._load_conversations()

    def _on_refresh_thread(self, _button):
        if self._pending_friend is not None:
            self.open_friend(*self._pending_friend)
        elif self._current is not None:
            self._load_thread(reset=True)

    def _on_load_older(self, _button):
        if self._current is not None and self._messages_cursor:
            self._load_thread(reset=False)

    def _on_new_message_clicked(self, _button):
        if self._on_new_message is not None:
            self._on_new_message()

    def _upsert_conversation(self, conversation):
        if not self._loaded:
            return
        for index, existing in enumerate(self._conversations):
            if existing["id"] == conversation["id"]:
                merged = dict(existing)
                merged.update(conversation)
                users = dict(existing.get("users") or {})
                users.update(conversation.get("users") or {})
                merged["users"] = users
                self._conversations[index] = merged
                break
        else:
            self._conversations.insert(0, conversation)
        self._conversations.sort(
            key=lambda item: item.get("updated") or "", reverse=True
        )

    def open_friend(self, friend_id, display_name):
        cookie = self._cookie
        if not cookie or self._user_id is None:
            return
        self._pending_friend = (friend_id, display_name)
        self._current = None
        self._open_generation += 1
        generation = self._open_generation
        self._thread_generation += 1
        self._messages = []
        self._messages_cursor = None
        self._thread_avatar.set_text(display_name[:1].upper() if display_name else "?")
        self._thread_title.set_text(display_name or "Conversation")
        self._message_entry.set_placeholder_text(
            f"Message {display_name or 'friend'}"
        )
        self._set_compose_enabled(False)
        self._set_compose_error("")
        self._render_thread_placeholder("Opening conversation…")
        self._stack.set_visible_child_name("content")
        self._inner_stack.set_visible_child_name("thread")
        self._notify_back_state()

        def done(result):
            if generation != self._open_generation:
                return
            if isinstance(result, Exception):
                if isinstance(result, api.HttpError) and result.status == 401:
                    return
                print(f"roblox-launcher: open chat: {result}", file=sys.stderr)
                self._render_thread_error(
                    "Could not open this conversation.",
                    retry=lambda: self.open_friend(friend_id, display_name),
                )
                return
            conversation = result
            users = conversation.setdefault("users", {})
            if friend_id not in users:
                fallback = display_name or f"user{friend_id}"
                users[friend_id] = {"name": fallback, "display_name": fallback}
            if not conversation.get("participants"):
                conversation["participants"] = [self._user_id, friend_id]
            self._pending_friend = None
            self._upsert_conversation(conversation)
            self._open_conversation(conversation)

        self._api_pool.submit(
            self._guard(
                cookie,
                lambda: api.start_one_to_one_conversation(cookie, friend_id),
            ),
            done,
        )

    def show_friend_picker(self):
        self._open_generation += 1
        self._thread_generation += 1
        self._current = None
        self._inner_stack.set_visible_child_name("picker")
        self._stack.set_visible_child_name("content")
        self._notify_back_state()
        body = self._picker_body
        self._clear_box(body)
        if not self._friends:
            label = Gtk.Label(label="No friends to message yet.")
            label.add_css_class("dim-label")
            label.set_halign(Gtk.Align.CENTER)
            label.set_margin_top(24)
            body.append(label)
            return
        listbox = Gtk.ListBox()
        listbox.add_css_class("boxed-list")
        listbox.set_selection_mode(Gtk.SelectionMode.NONE)
        mapping = {}
        picker_avatars = {}
        generation = self._picker_generation
        for friend in sorted(
            self._friends,
            key=lambda item: (
                item.get("display_name") or item["name"]
            ).lower(),
        ):
            name = friend.get("display_name") or friend["name"]
            row = Gtk.ListBoxRow()
            inner = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
            inner.set_margin_top(8)
            inner.set_margin_bottom(8)
            inner.set_margin_start(12)
            inner.set_margin_end(12)
            avatar = Adw.Avatar.new(36, name, True)
            inner.append(avatar)
            picker_avatars[friend["id"]] = avatar
            texts = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=1)
            texts.set_hexpand(True)
            texts.set_valign(Gtk.Align.CENTER)
            display = Gtk.Label(label=name)
            display.set_xalign(0.0)
            display.add_css_class("row-title")
            texts.append(display)
            username = Gtk.Label(label="@" + friend["name"])
            username.set_xalign(0.0)
            username.add_css_class("dim-label")
            texts.append(username)
            inner.append(texts)
            row.set_child(inner)
            mapping[row] = friend
            listbox.append(row)
        listbox.connect(
            "row-activated",
            lambda _lb, row, mapping=mapping: self.open_friend(
                mapping[row]["id"],
                mapping[row].get("display_name") or mapping[row]["name"],
            )
            if row in mapping
            else None,
        )
        body.append(listbox)

        def got_urls(result):
            if generation != self._picker_generation or isinstance(result, Exception):
                return
            for user_id, url in result.items():
                avatar = picker_avatars.get(user_id)
                if avatar is None:
                    continue
                fetch_texture(
                    self._thumb_pool,
                    url,
                    avatar.set_custom_image,
                    lambda: generation == self._picker_generation,
                )

        self._api_pool.submit(
            lambda: api.fetch_headshot_urls(list(picker_avatars)), got_urls
        )


class ProfileView(Gtk.Box):
    def __init__(
        self,
        api_pool,
        thumb_pool,
        on_open_game=None,
        on_message=None,
        on_title=None,
        on_join=None,
    ):
        super().__init__(orientation=Gtk.Orientation.VERTICAL)
        self.set_hexpand(True)
        self.set_vexpand(True)
        self._api_pool = api_pool
        self._thumb_pool = thumb_pool
        self._on_open_game = on_open_game
        self._on_message = on_message
        self._on_title = on_title
        self._on_join = on_join
        self._generation = 0
        self._user_id = None
        self._name_hint = ""
        self._cookie = None
        self._can_message = False
        self._loaded_key = None

        self._stack = Gtk.Stack()
        self._stack.set_transition_type(Gtk.StackTransitionType.CROSSFADE)
        self._stack.set_hexpand(True)
        self._stack.set_vexpand(True)
        self.append(self._stack)

        loading = Adw.StatusPage(
            title="Loading profile…",
            description="Fetching this player's public profile from Roblox.",
        )
        spinner = Adw.Spinner()
        spinner.set_size_request(32, 32)
        loading.set_child(spinner)
        self._stack.add_named(loading, "loading")

        error = Adw.StatusPage(
            icon_name="dialog-warning-symbolic",
            title="Could not load this profile",
            description="Check your connection and try again.",
        )
        retry = Gtk.Button(label="Try Again")
        retry.add_css_class("pill")
        retry.add_css_class("suggested-action")
        retry.set_halign(Gtk.Align.CENTER)
        retry.connect("clicked", lambda _button: self._reload())
        error.set_child(retry)
        self._stack.add_named(error, "error")

        self._scroller = Gtk.ScrolledWindow()
        self._scroller.set_hexpand(True)
        self._scroller.set_vexpand(True)
        self._scroller.set_policy(Gtk.PolicyType.NEVER, Gtk.PolicyType.AUTOMATIC)
        clamp = Adw.Clamp(maximum_size=900, tightening_threshold=820)
        self._content = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=14)
        self._content.set_margin_top(18)
        self._content.set_margin_bottom(24)
        self._content.set_margin_start(18)
        self._content.set_margin_end(18)
        clamp.set_child(self._content)
        self._scroller.set_child(clamp)
        self._stack.add_named(self._scroller, "content")

    def open(
        self, user_id, name_hint="", cookie=None, can_message=False, force=False
    ):
        self._user_id = user_id
        self._name_hint = name_hint or "Player"
        self._cookie = cookie
        self._can_message = can_message
        key = (user_id, cookie, can_message)
        if (
            not force
            and self._loaded_key == key
            and self._stack.get_visible_child_name() == "content"
        ):
            return
        self._reload()

    def reload(self):
        if self._user_id is None:
            return
        self._loaded_key = None
        self._reload()

    def _reload(self):
        if self._user_id is None:
            return
        self._generation += 1
        generation = self._generation
        self._stack.set_visible_child_name("loading")
        user_id = self._user_id
        cookie = self._cookie
        request_key = (user_id, cookie, self._can_message)

        def done(result):
            if generation != self._generation:
                return
            if isinstance(result, Exception):
                print(f"roblox-launcher: profile: {result}", file=sys.stderr)
                self._loaded_key = None
                self._stack.set_visible_child_name("error")
                return
            self._loaded_key = request_key
            self._render(result, generation)
            self._scroller.get_vadjustment().set_value(0)
            self._stack.set_visible_child_name("content")
            name = result.get("display_name") or result.get("name")
            if name and self._on_title is not None:
                self._on_title(user_id, name)

        self._api_pool.submit(lambda: api.fetch_profile(user_id, cookie), done)

    def _clear_content(self):
        child = self._content.get_first_child()
        while child is not None:
            next_child = child.get_next_sibling()
            self._content.remove(child)
            child = next_child

    def _append_heading(self, title, detail=""):
        row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        heading = Gtk.Label(label=title)
        heading.set_xalign(0.0)
        heading.set_hexpand(True)
        heading.add_css_class("heading")
        row.append(heading)
        if detail:
            note = Gtk.Label(label=detail)
            note.add_css_class("dim-label")
            row.append(note)
        self._content.append(row)

    def _on_favorite_activated(self, _listbox, row, games):
        if self._on_open_game is None:
            return
        index = row.get_index()
        if 0 <= index < len(games):
            self._on_open_game(dict(games[index]))

    def _render(self, profile, generation):
        self._clear_content()
        name = (
            profile.get("display_name")
            or profile.get("name")
            or self._name_hint
        )
        presence = profile.get("presence")
        if not isinstance(presence, dict):
            presence = None
        presence_type = presence.get("type", 0) if presence else 0

        header = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=16)
        avatar_frame = Gtk.Box()
        avatar_frame.add_css_class("profile-avatar")
        avatar_frame.set_size_request(148, 148)
        avatar_frame.set_valign(Gtk.Align.START)
        avatar_stack = Gtk.Overlay()
        avatar_stack.set_hexpand(True)
        avatar_stack.set_vexpand(True)
        fallback = Adw.Avatar.new(104, name, True)
        fallback.set_halign(Gtk.Align.CENTER)
        fallback.set_valign(Gtk.Align.CENTER)
        avatar_stack.set_child(fallback)
        picture = Gtk.Picture()
        picture.set_content_fit(Gtk.ContentFit.CONTAIN)
        picture.set_can_shrink(True)
        picture.set_hexpand(True)
        picture.set_vexpand(True)
        avatar_stack.add_overlay(picture)
        avatar_frame.append(avatar_stack)
        header.append(avatar_frame)

        texts = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=6)
        texts.set_hexpand(True)
        texts.set_valign(Gtk.Align.CENTER)
        display = Gtk.Label(label=name)
        display.set_xalign(0.0)
        display.set_wrap(True)
        display.set_wrap_mode(Pango.WrapMode.WORD_CHAR)
        display.add_css_class("title-1")
        texts.append(display)
        username = Gtk.Label(label="@" + profile["name"])
        username.set_xalign(0.0)
        username.set_ellipsize(Pango.EllipsizeMode.END)
        username.add_css_class("dim-label")
        texts.append(username)

        badge_flow = Gtk.FlowBox()
        badge_flow.set_selection_mode(Gtk.SelectionMode.NONE)
        badge_flow.set_max_children_per_line(4)
        badge_flow.set_min_children_per_line(1)
        badge_flow.set_column_spacing(10)
        badge_flow.set_row_spacing(4)
        badge_flow.set_halign(Gtk.Align.START)
        if profile.get("verified"):
            verified = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=4)
            verified.append(
                Gtk.Image.new_from_icon_name("object-select-symbolic")
            )
            verified.append(Gtk.Label(label="Verified"))
            badge_flow.insert(verified, -1)
        if profile.get("premium"):
            badge_flow.insert(Gtk.Label(label="Premium"), -1)
        if profile.get("admin"):
            badge_flow.insert(Gtk.Label(label="Roblox Admin"), -1)
        if profile.get("banned"):
            banned = Gtk.Label(label="Account banned")
            banned.add_css_class("dim-label")
            badge_flow.insert(banned, -1)
        joined = format_profile_date(profile.get("created"))
        if joined:
            age = format_account_age(profile.get("created"))
            joined_text = f"Joined {joined}"
            if age:
                joined_text += f" (account age: {age})"
            joined_label = Gtk.Label(label=joined_text)
            joined_label.add_css_class("dim-label")
            badge_flow.insert(joined_label, -1)
        if badge_flow.get_first_child() is not None:
            texts.append(badge_flow)

        presence_text = ""
        if presence is not None:
            if presence_type == 2:
                presence_text = (
                    f"Playing {presence.get('location') or 'a game'}"
                )
            elif presence_type == 3:
                presence_text = "In Studio"
            elif presence_type == 1:
                presence_text = "Online"
            else:
                seen = format_relative_time(presence.get("last_online"))
                if seen:
                    presence_text = f"Last seen {seen}"
        if presence_text:
            status = Gtk.Label(label=presence_text)
            status.set_xalign(0.0)
            status.set_ellipsize(Pango.EllipsizeMode.END)
            status.set_tooltip_text(presence_text)
            status.add_css_class(
                "success" if presence_type in (1, 2, 3) else "dim-label"
            )
            texts.append(status)

        actions = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        place_id = presence.get("place_id") if presence else None
        game_id = presence.get("game_id") if presence else None
        if (
            presence_type == 2
            and place_id is not None
            and game_id
            and self._on_join is not None
        ):
            join = Gtk.Button()
            join.add_css_class("pill")
            join.add_css_class("suggested-action")
            join.set_tooltip_text(
                "Join this server in Nightcap. Roblox queues you if it is full."
            )
            join_box = Gtk.Box(
                orientation=Gtk.Orientation.HORIZONTAL, spacing=6
            )
            join_box.append(
                Gtk.Image.new_from_icon_name(
                    "media-playback-start-symbolic"
                )
            )
            join_box.append(Gtk.Label(label="Join"))
            join.set_child(join_box)
            join.connect(
                "clicked",
                lambda _button, place=place_id, game=game_id: self._on_join(
                    place, game
                ),
            )
            actions.append(join)
        if (
            self._on_message is not None
            and self._can_message
            and self._user_id is not None
        ):
            message = Gtk.Button()
            message.add_css_class("pill")
            message.set_tooltip_text(f"Message {name}")
            message_box = Gtk.Box(
                orientation=Gtk.Orientation.HORIZONTAL, spacing=6
            )
            message_box.append(
                Gtk.Image.new_from_icon_name("mail-unread-symbolic")
            )
            message_box.append(Gtk.Label(label="Message"))
            message.set_child(message_box)
            message.connect(
                "clicked",
                lambda _button, user_id=self._user_id, display_name=name: self._on_message(
                    user_id, display_name
                ),
            )
            actions.append(message)
        if actions.get_first_child() is not None:
            texts.append(actions)
        header.append(texts)
        self._content.append(header)

        avatar_url = profile.get("avatar_url")
        if avatar_url:

            def set_avatar(texture):
                picture.set_paintable(texture)
                fallback.set_visible(False)

            fetch_texture(
                self._thumb_pool,
                avatar_url,
                set_avatar,
                lambda: generation == self._generation,
            )

        stat_items = [
            ("Friends", "friends"),
            ("Followers", "followers"),
            ("Following", "following"),
        ]
        if isinstance(profile.get("mutual_friends"), int):
            stat_items.append(("Mutual", "mutual_friends"))
        stats = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
        stats.set_homogeneous(True)
        stats.add_css_class("card")
        for label, key in stat_items:
            stat = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=2)
            stat.set_margin_top(12)
            stat.set_margin_bottom(12)
            stat.set_margin_start(8)
            stat.set_margin_end(8)
            value = profile.get(key)
            number = Gtk.Label(
                label=api.format_count(value) if isinstance(value, int) else "—"
            )
            number.set_halign(Gtk.Align.CENTER)
            number.add_css_class("title-2")
            stat.append(number)
            caption = Gtk.Label(label=label)
            caption.set_halign(Gtk.Align.CENTER)
            caption.add_css_class("dim-label")
            stat.append(caption)
            if isinstance(value, int):
                stat.set_tooltip_text(f"{value:,} {label.lower()}")
            stats.append(stat)
        self._content.append(stats)

        relation_rows = []
        since = format_profile_date(profile.get("friends_since"))
        if since:
            relation_rows.append(("Friends since", since))
        if isinstance(profile.get("mutual_friends"), int):
            relation_rows.append(
                ("Mutual friends", api.format_count(profile["mutual_friends"]))
            )
        if profile.get("verified_age"):
            relation_rows.append(("Age verification", str(profile["verified_age"])))
        if profile.get("friend_origin"):
            origin = format_friend_origin(profile["friend_origin"])
            if origin:
                relation_rows.append(("Friended from", origin))
        if relation_rows:
            self._append_heading("Relationship")
            listbox = Gtk.ListBox()
            listbox.add_css_class("boxed-list")
            listbox.set_selection_mode(Gtk.SelectionMode.NONE)
            listbox.set_valign(Gtk.Align.START)
            for label_text, value_text in relation_rows:
                row = Gtk.ListBoxRow()
                row.set_activatable(False)
                row.set_selectable(False)
                inner = Gtk.Box(
                    orientation=Gtk.Orientation.HORIZONTAL, spacing=12
                )
                inner.set_margin_top(8)
                inner.set_margin_bottom(8)
                inner.set_margin_start(12)
                inner.set_margin_end(12)
                label = Gtk.Label(label=label_text)
                label.set_xalign(0.0)
                label.set_hexpand(True)
                label.add_css_class("dim-label")
                inner.append(label)
                value = Gtk.Label(label=value_text)
                value.set_xalign(1.0)
                value.set_ellipsize(Pango.EllipsizeMode.END)
                value.set_max_width_chars(34)
                value.set_tooltip_text(value_text)
                inner.append(value)
                row.set_child(inner)
                listbox.append(row)
            self._content.append(listbox)

        description = (profile.get("description") or "").strip()
        if description:
            self._append_heading("About")
            about = Gtk.Label(label=description)
            about.set_xalign(0.0)
            about.set_wrap(True)
            about.set_wrap_mode(Pango.WrapMode.WORD_CHAR)
            about.set_selectable(True)
            about.set_max_width_chars(90)
            self._content.append(about)

        wearing = [
            item
            for item in (profile.get("wearing") or [])
            if isinstance(item, dict) and item.get("name")
        ]
        if wearing:
            count = len(wearing)
            self._append_heading(
                "Currently Wearing", f"{count} item" + ("" if count == 1 else "s")
            )
            flow = Gtk.FlowBox()
            flow.set_selection_mode(Gtk.SelectionMode.NONE)
            flow.set_homogeneous(False)
            flow.set_max_children_per_line(3)
            flow.set_min_children_per_line(1)
            flow.set_row_spacing(6)
            flow.set_column_spacing(6)
            flow.set_valign(Gtk.Align.START)
            for item in wearing:
                text = f"{item.get('type') or 'Item'}: {item['name']}"
                chip = Gtk.Label(label=text)
                chip.set_xalign(0.0)
                chip.set_ellipsize(Pango.EllipsizeMode.END)
                chip.set_max_width_chars(38)
                chip.set_tooltip_text(text)
                chip.add_css_class("chip")
                flow.insert(chip, -1)
            self._content.append(flow)

        outfits = [
            outfit
            for outfit in (profile.get("outfits") or [])
            if isinstance(outfit, dict) and outfit.get("name")
        ]
        if outfits:
            self._append_heading("Outfits", f"{len(outfits)} saved")
            flow = Gtk.FlowBox()
            flow.set_selection_mode(Gtk.SelectionMode.NONE)
            flow.set_homogeneous(True)
            flow.set_max_children_per_line(4)
            flow.set_min_children_per_line(2)
            flow.set_row_spacing(8)
            flow.set_column_spacing(8)
            flow.set_valign(Gtk.Align.START)
            for outfit in outfits:
                tile = Gtk.Box(
                    orientation=Gtk.Orientation.VERTICAL, spacing=4
                )
                tile.set_size_request(132, -1)
                tile.set_tooltip_text(outfit["name"])
                frame = Gtk.Overlay()
                frame.add_css_class("badge-frame")
                frame.set_overflow(Gtk.Overflow.HIDDEN)
                frame.set_size_request(112, 112)
                frame.set_halign(Gtk.Align.CENTER)
                placeholder = Gtk.Image.new_from_icon_name(
                    "insert-image-symbolic"
                )
                placeholder.set_pixel_size(24)
                placeholder.set_halign(Gtk.Align.CENTER)
                placeholder.set_valign(Gtk.Align.CENTER)
                placeholder.add_css_class("dim-label")
                frame.set_child(placeholder)
                picture = Gtk.Picture()
                picture.set_content_fit(Gtk.ContentFit.COVER)
                picture.set_can_shrink(True)
                picture.set_halign(Gtk.Align.FILL)
                picture.set_valign(Gtk.Align.FILL)
                picture.set_hexpand(True)
                picture.set_vexpand(True)
                frame.add_overlay(picture)
                frame.set_measure_overlay(picture, False)
                tile.append(frame)
                name_label = Gtk.Label(label=outfit["name"])
                name_label.set_xalign(0.5)
                name_label.set_justify(Gtk.Justification.CENTER)
                name_label.set_wrap(True)
                name_label.set_wrap_mode(Pango.WrapMode.WORD_CHAR)
                name_label.set_lines(2)
                name_label.set_ellipsize(Pango.EllipsizeMode.END)
                tile.append(name_label)
                url = outfit.get("thumbnail_url")
                if url:

                    def apply(
                        texture, picture=picture, placeholder=placeholder
                    ):
                        picture.set_paintable(texture)
                        placeholder.set_visible(False)

                    fetch_texture(
                        self._thumb_pool,
                        url,
                        apply,
                        lambda: generation == self._generation,
                    )
                flow.insert(tile, -1)
            self._content.append(flow)

        favorites = [
            game
            for game in (profile.get("favorite_games") or [])
            if isinstance(game, dict) and game.get("name")
        ]
        if favorites:
            self._append_heading(
                "Favorite Games",
                f"{len(favorites)} shown",
            )
            listbox = Gtk.ListBox()
            listbox.add_css_class("boxed-list")
            listbox.set_selection_mode(Gtk.SelectionMode.NONE)
            listbox.set_valign(Gtk.Align.START)
            for game in favorites:
                row = Gtk.ListBoxRow()
                row.set_activatable(self._on_open_game is not None)
                row.set_selectable(False)
                inner = Gtk.Box(
                    orientation=Gtk.Orientation.HORIZONTAL, spacing=10
                )
                inner.set_margin_top(8)
                inner.set_margin_bottom(8)
                inner.set_margin_start(12)
                inner.set_margin_end(12)
                game_texts = Gtk.Box(
                    orientation=Gtk.Orientation.VERTICAL, spacing=0
                )
                game_texts.set_hexpand(True)
                game_texts.set_valign(Gtk.Align.CENTER)
                title = Gtk.Label(label=game["name"])
                title.set_xalign(0.0)
                title.set_ellipsize(Pango.EllipsizeMode.END)
                title.add_css_class("row-title")
                game_texts.append(title)
                meta_parts = []
                if game.get("creator"):
                    meta_parts.append(game["creator"])
                if game.get("players"):
                    meta_parts.append(
                        f"{api.format_count(game['players'])} playing"
                    )
                if meta_parts:
                    meta = Gtk.Label(label="  ·  ".join(meta_parts))
                    meta.set_xalign(0.0)
                    meta.set_ellipsize(Pango.EllipsizeMode.END)
                    meta.add_css_class("dim-label")
                    game_texts.append(meta)
                inner.append(game_texts)
                if self._on_open_game is not None:
                    chevron = Gtk.Image.new_from_icon_name(
                        "go-next-symbolic"
                    )
                    chevron.set_valign(Gtk.Align.CENTER)
                    chevron.add_css_class("dim-label")
                    inner.append(chevron)
                    row.set_tooltip_text("Open game page")
                row.set_child(inner)
                listbox.append(row)
            listbox.connect(
                "row-activated", self._on_favorite_activated, favorites
            )
            self._content.append(listbox)

        groups = [
            group
            for group in (profile.get("groups") or [])
            if isinstance(group, dict) and group.get("name")
        ]
        if groups:
            self._append_heading("Groups", f"{len(groups)}")
            listbox = Gtk.ListBox()
            listbox.add_css_class("boxed-list")
            listbox.set_selection_mode(Gtk.SelectionMode.NONE)
            listbox.set_valign(Gtk.Align.START)
            for group in groups[:10]:
                row = Gtk.ListBoxRow()
                row.set_activatable(False)
                row.set_selectable(False)
                inner = Gtk.Box(
                    orientation=Gtk.Orientation.HORIZONTAL, spacing=10
                )
                inner.set_margin_top(8)
                inner.set_margin_bottom(8)
                inner.set_margin_start(12)
                inner.set_margin_end(12)
                group_texts = Gtk.Box(
                    orientation=Gtk.Orientation.VERTICAL, spacing=0
                )
                group_texts.set_hexpand(True)
                group_texts.set_valign(Gtk.Align.CENTER)
                name_row = Gtk.Box(
                    orientation=Gtk.Orientation.HORIZONTAL, spacing=4
                )
                if group.get("verified"):
                    name_row.append(
                        Gtk.Image.new_from_icon_name(
                            "object-select-symbolic"
                        )
                    )
                title = Gtk.Label(label=group["name"])
                title.set_xalign(0.0)
                title.set_ellipsize(Pango.EllipsizeMode.END)
                title.add_css_class("row-title")
                name_row.append(title)
                group_texts.append(name_row)
                meta_parts = [group.get("role") or "Member"]
                if isinstance(group.get("members"), int):
                    meta_parts.append(
                        f"{api.format_count(group['members'])} members"
                    )
                meta = Gtk.Label(label="  ·  ".join(meta_parts))
                meta.set_xalign(0.0)
                meta.set_ellipsize(Pango.EllipsizeMode.END)
                meta.add_css_class("dim-label")
                group_texts.append(meta)
                inner.append(group_texts)
                row.set_child(inner)
                listbox.append(row)
            self._content.append(listbox)
            if len(groups) > 10:
                more = Gtk.Label(label=f"and {len(groups) - 10} more groups")
                more.set_xalign(0.0)
                more.add_css_class("dim-label")
                self._content.append(more)


class RobloxLauncher(Adw.Application):
    def __init__(self):
        super().__init__(
            application_id=api.APP_ID,
            flags=Gio.ApplicationFlags.DEFAULT_FLAGS,
        )
        self.window = None
        self.connect("activate", self._on_activate)
        self._api_pool = WorkerPool(3, "roblox-api")
        self._thumb_pool = WorkerPool(6, "roblox-thumb")
        self._search_timer = 0
        self._search_generation = 0
        self._search_changed_handler = 0
        self._sorts_loaded = False
        self._loading_sorts = False
        self._sort_views = {}
        self._sort_cache = {}
        self._current_sort = None
        self._search_view = None
        self._cookie = api.load_cookie()
        self._account = None
        self._account_state = "signed_out"
        self._account_note = None
        self._account_box = None
        self._account_avatar = None
        self._session_generation = 0
        self._page = "sections"
        self._section = "charts"
        self._current_game = None
        self._game_view_key = None
        self._profile_user_id = None
        self._profile_name = ""
        self._back_stack = []
        self._forward_stack = []
        self._recommended_cache = None
        self._favorites_cache = None
        self._continue_cache = None
        self._friends_cache = None
        self._friends_loading = False
        self._friends_waiters = []
        self._messages_view = None
        self._recent_view = None
        self._profile_view = None
        self._nav_rows = {}
        self._recommended_view = None
        self._favorites_view = None
        self._continue_view = None
        self._friends_view = None
        self._game_view = None
        self.search_entry = None
        self.back_button = None
        self.forward_button = None
        self._toast_overlay = None
        self._header_title = None
        self._header_stack = None
        self._nav_list = None
        self._outer_stack = None
        self._sections_stack = None

    def _on_activate(self, _application):
        if self.window is None:
            self._install_css()
            self._build_window()
            self.search_entry.grab_focus()
        self.window.present()

    def _install_css(self):
        provider = Gtk.CssProvider()
        provider.load_from_string(CSS)
        display = Gdk.Display.get_default()
        if display is not None:
            Gtk.StyleContext.add_provider_for_display(
                display,
                provider,
                Gtk.STYLE_PROVIDER_PRIORITY_APPLICATION,
            )

    def _build_window(self):
        self.window = Adw.ApplicationWindow(application=self)
        self.window.set_title("Roblox Launcher")
        self.window.set_default_size(1120, 760)
        self.window.set_size_request(780, 520)

        split = Adw.NavigationSplitView()
        split.set_min_sidebar_width(230)
        split.set_max_sidebar_width(260)
        split.set_sidebar_width_fraction(0.24)
        split.set_sidebar(
            Adw.NavigationPage.new(self._build_sidebar(), "Roblox Launcher")
        )
        split.set_content(Adw.NavigationPage.new(self._build_content(), "Roblox"))
        self.window.set_content(split)

        key_controller = Gtk.EventControllerKey()
        key_controller.set_propagation_phase(Gtk.PropagationPhase.CAPTURE)
        key_controller.connect("key-pressed", self._on_key_pressed)
        self.window.add_controller(key_controller)

        self._page = "sections"
        self._section = "charts"
        self._update_header()
        self._load_sorts()
        if self._cookie:
            self._restore_session()
        else:
            self._account_state = "signed_out"
            self._render_account()
        self._update_nav_visibility()

    def _build_sidebar(self):
        toolbar = Adw.ToolbarView()
        header = Adw.HeaderBar()
        toolbar.add_top_bar(header)

        outer = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        outer.set_hexpand(True)
        outer.set_vexpand(True)

        self._nav_list = Gtk.ListBox()
        self._nav_list.add_css_class("navigation-sidebar")
        self._nav_list.set_selection_mode(Gtk.SelectionMode.SINGLE)
        self._nav_list.set_margin_top(6)
        self._nav_rows = {}
        for key, label, icon_name in NAV_ITEMS:
            row = Gtk.ListBoxRow()
            box = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=12)
            box.set_margin_top(8)
            box.set_margin_bottom(8)
            box.set_margin_start(12)
            box.set_margin_end(12)
            box.append(Gtk.Image.new_from_icon_name(icon_name))
            label_widget = Gtk.Label(label=label)
            label_widget.set_xalign(0.0)
            label_widget.set_hexpand(True)
            box.append(label_widget)
            row.set_child(box)
            self._nav_list.append(row)
            self._nav_rows[key] = row
        self._nav_list.connect("row-activated", self._on_nav_activated)
        outer.append(self._nav_list)

        spacer = Gtk.Box()
        spacer.set_vexpand(True)
        outer.append(spacer)
        outer.append(Gtk.Separator())
        self._account_box = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=8)
        self._account_box.set_margin_top(10)
        self._account_box.set_margin_bottom(14)
        self._account_box.set_margin_start(12)
        self._account_box.set_margin_end(12)
        outer.append(self._account_box)
        toolbar.set_content(outer)
        return toolbar

    def _render_account(self):
        if self._account_box is None:
            return
        child = self._account_box.get_first_child()
        while child is not None:
            next_child = child.get_next_sibling()
            self._account_box.remove(child)
            child = next_child
        self._account_avatar = None

        if self._account_state == "checking":
            row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=8)
            row.set_halign(Gtk.Align.CENTER)
            spinner = Adw.Spinner()
            spinner.set_size_request(16, 16)
            row.append(spinner)
            label = Gtk.Label(label="Checking saved sign-in…")
            label.add_css_class("dim-label")
            row.append(label)
            self._account_box.append(row)
            return

        account = self._account
        if self._account_state == "signed_in" and account:
            name = account.get("display_name") or account.get("name")
            row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=10)
            avatar = Adw.Avatar.new(40, name, True)
            row.append(avatar)
            self._account_avatar = avatar
            texts = Gtk.Box(orientation=Gtk.Orientation.VERTICAL, spacing=0)
            texts.set_hexpand(True)
            texts.set_valign(Gtk.Align.CENTER)
            display = Gtk.Label(label=name)
            display.set_xalign(0.0)
            display.set_ellipsize(Pango.EllipsizeMode.END)
            display.set_max_width_chars(22)
            display.add_css_class("friend-name")
            texts.append(display)
            username = Gtk.Label(label="@" + account["name"])
            username.set_xalign(0.0)
            username.set_ellipsize(Pango.EllipsizeMode.END)
            username.set_max_width_chars(22)
            username.add_css_class("dim-label")
            texts.append(username)
            row.append(texts)
            self._account_box.append(row)

            actions = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL, spacing=6)
            robux = account.get("robux")
            robux_text = (
                f"{robux:,} Robux"
                if isinstance(robux, int) and not isinstance(robux, bool)
                else ""
            )
            robux_label = Gtk.Label(label=robux_text)
            robux_label.set_xalign(0.0)
            robux_label.set_hexpand(True)
            robux_label.add_css_class("dim-label")
            robux_label.set_visible(bool(robux_text))
            actions.append(robux_label)
            sign_out = Gtk.Button(label="Sign Out")
            sign_out.add_css_class("flat")
            sign_out.connect("clicked", self._on_sign_out_clicked)
            actions.append(sign_out)
            self._account_box.append(actions)

            avatar_url = account.get("avatar_url")
            if avatar_url:
                fetch_texture(
                    self._thumb_pool,
                    avatar_url,
                    avatar.set_custom_image,
                    lambda: self._account_avatar is avatar,
                )
            return

        if self._account_note:
            note = Gtk.Label(label=self._account_note)
            note.set_wrap(True)
            note.set_xalign(0.0)
            note.add_css_class("dim-label")
            self._account_box.append(note)
        sign_in = Gtk.Button(label="Sign in to Roblox")
        sign_in.add_css_class("pill")
        sign_in.add_css_class("suggested-action")
        sign_in.set_halign(Gtk.Align.FILL)
        sign_in.connect("clicked", self._on_sign_in_clicked)
        self._account_box.append(sign_in)
        hint = Gtk.Label(
            label="Uses a cookie from your browser. Saved in a private file."
        )
        hint.set_wrap(True)
        hint.set_xalign(0.0)
        hint.add_css_class("dim-label")
        self._account_box.append(hint)

    def _update_nav_visibility(self):
        signed_in = self._account is not None
        for key in SIGNED_IN_SECTIONS:
            row = self._nav_rows.get(key)
            if row is not None:
                row.set_visible(signed_in)
                row.set_sensitive(True)
                row.set_tooltip_text(None)

    def _build_content(self):
        toolbar = Adw.ToolbarView()
        header = Adw.HeaderBar()

        self.back_button = Gtk.Button()
        self.back_button.set_child(Gtk.Image.new_from_icon_name("go-previous-symbolic"))
        self.back_button.set_tooltip_text("Back (Alt+Left, Backspace or Escape)")
        self.back_button.add_css_class("flat")
        self.back_button.set_visible(False)
        self.back_button.connect("clicked", lambda _button: self._go_back())
        header.pack_start(self.back_button)

        self.forward_button = Gtk.Button()
        self.forward_button.set_child(Gtk.Image.new_from_icon_name("go-next-symbolic"))
        self.forward_button.set_tooltip_text("Forward (Alt+Right)")
        self.forward_button.add_css_class("flat")
        self.forward_button.set_visible(False)
        self.forward_button.connect("clicked", lambda _button: self._go_forward())
        header.pack_start(self.forward_button)

        self._header_stack = Gtk.Stack()
        self._header_stack.set_transition_type(Gtk.StackTransitionType.CROSSFADE)
        self.search_entry = Gtk.SearchEntry()
        self.search_entry.set_placeholder_text("Search games and people")
        self.search_entry.set_size_request(380, -1)
        self._search_changed_handler = self.search_entry.connect(
            "search-changed", self._on_search_changed
        )
        self._header_stack.add_named(self.search_entry, "search")
        self._header_title = Gtk.Label()
        self._header_title.set_ellipsize(Pango.EllipsizeMode.END)
        self._header_title.set_max_width_chars(44)
        self._header_title.add_css_class("title")
        self._header_stack.add_named(self._header_title, "title")
        self._header_stack.set_visible_child_name("search")
        header.set_title_widget(self._header_stack)

        refresh_button = Gtk.Button()
        refresh_button.set_child(Gtk.Image.new_from_icon_name("view-refresh-symbolic"))
        refresh_button.set_tooltip_text("Refresh (Ctrl+R)")
        refresh_button.add_css_class("flat")
        refresh_button.connect("clicked", self._on_refresh)
        header.pack_end(refresh_button)

        shortcuts_button = Gtk.Button()
        shortcuts_button.set_child(
            Gtk.Image.new_from_icon_name("input-keyboard-symbolic")
        )
        shortcuts_button.set_tooltip_text("Keyboard shortcuts (F1)")
        shortcuts_button.add_css_class("flat")
        shortcuts_button.connect("clicked", lambda _button: self._show_shortcuts())
        header.pack_end(shortcuts_button)
        toolbar.add_top_bar(header)

        self._outer_stack = Gtk.Stack()
        self._outer_stack.set_transition_type(Gtk.StackTransitionType.CROSSFADE)
        self._outer_stack.set_hexpand(True)
        self._outer_stack.set_vexpand(True)

        self._sections_stack = Gtk.Stack()
        self._sections_stack.set_transition_type(Gtk.StackTransitionType.CROSSFADE)
        self._sections_stack.add_named(self._build_browse(), "charts")

        self._recommended_view = GameGridView(
            self._api_pool, self._thumb_pool, self._open_game
        )
        self._recommended_view.set_empty_text(
            "No recommendations yet",
            "Play and favorite games on Roblox to improve recommendations.",
        )
        self._sections_stack.add_named(self._recommended_view, "recommended")

        self._favorites_view = GameGridView(
            self._api_pool, self._thumb_pool, self._open_game
        )
        self._favorites_view.set_empty_text(
            "No favorites yet", "Favorite games on Roblox and they appear here."
        )
        self._sections_stack.add_named(self._favorites_view, "favorites")

        self._continue_view = GameGridView(
            self._api_pool, self._thumb_pool, self._open_game
        )
        self._continue_view.set_empty_text(
            "Nothing to continue", "Play a game and it shows up here."
        )
        self._sections_stack.add_named(self._continue_view, "continue")

        self._friends_view = FriendsView(
            self._api_pool,
            self._thumb_pool,
            self._on_join_instance,
            on_message=self._on_message_friend,
            on_profile=self._on_profile,
        )
        self._sections_stack.add_named(self._friends_view, "friends")

        self._messages_view = MessagesView(
            self._api_pool,
            self._thumb_pool,
            self._session_guarded,
            self._on_new_message,
            on_profile=self._on_profile,
            on_back_state=self._on_messages_state_changed,
        )
        self._sections_stack.add_named(self._messages_view, "messages")

        self._recent_view = RecentServersView(
            self._api_pool,
            self._thumb_pool,
            lambda: self._cookie if self._account else None,
            self._on_join_instance,
            self._on_play_place,
        )
        self._sections_stack.add_named(self._recent_view, "recent")
        self._sections_stack.set_visible_child_name("charts")
        self._outer_stack.add_named(self._sections_stack, "sections")

        self._search_view = SearchView(
            self._api_pool,
            self._thumb_pool,
            self._open_game,
            on_profile=self._on_profile,
            on_message=self._on_message_friend,
        )
        self._outer_stack.add_named(self._search_view, "search")

        self._game_view = GameDetailView(
            self._api_pool,
            self._thumb_pool,
            self._on_play_place,
            self._on_join_instance,
            self._on_toggle_favorite,
            self._expire_session,
            self._request_game_friends,
            self._on_profile,
            on_toast=self._toast,
        )
        self._outer_stack.add_named(self._game_view, "game")

        self._profile_view = ProfileView(
            self._api_pool,
            self._thumb_pool,
            on_open_game=self._open_game,
            on_message=self._on_message_friend,
            on_title=self._on_profile_title,
            on_join=self._on_join_instance,
        )
        self._outer_stack.add_named(self._profile_view, "profile")
        self._outer_stack.set_visible_child_name("sections")

        self._toast_overlay = Adw.ToastOverlay()
        self._toast_overlay.set_child(self._outer_stack)
        toolbar.set_content(self._toast_overlay)
        return toolbar

    def _build_browse(self):
        self._browse_stack = Gtk.Stack()
        self._browse_stack.set_transition_type(Gtk.StackTransitionType.CROSSFADE)

        loading = Adw.StatusPage(
            title="Loading Roblox charts…",
            description="Fetching popular games from Roblox.",
        )
        spinner = Adw.Spinner()
        spinner.set_size_request(32, 32)
        loading.set_child(spinner)
        self._browse_stack.add_named(loading, "loading")

        error = Adw.StatusPage(
            icon_name="dialog-warning-symbolic",
            title="Could not load Roblox charts",
            description="Check your connection and try again.",
        )
        retry = Gtk.Button(label="Try Again")
        retry.add_css_class("pill")
        retry.add_css_class("suggested-action")
        retry.set_halign(Gtk.Align.CENTER)
        retry.connect("clicked", lambda _button: self._load_sorts())
        error.set_child(retry)
        self._browse_stack.add_named(error, "error")

        content = Gtk.Box(orientation=Gtk.Orientation.VERTICAL)
        content.set_hexpand(True)
        content.set_vexpand(True)

        switcher_row = Gtk.Box(orientation=Gtk.Orientation.HORIZONTAL)
        switcher_row.set_margin_top(12)
        switcher_row.set_margin_bottom(4)
        switcher_row.set_margin_start(18)
        switcher_row.set_margin_end(18)
        self._sort_stack = Adw.ViewStack()
        self._sort_stack.set_hexpand(True)
        self._sort_stack.set_vexpand(True)
        switcher = Adw.ViewSwitcher()
        switcher.set_stack(self._sort_stack)
        switcher.set_policy(Adw.ViewSwitcherPolicy.WIDE)
        switcher.set_halign(Gtk.Align.START)
        switcher_row.append(switcher)
        content.append(switcher_row)
        content.append(self._sort_stack)
        self._browse_stack.add_named(content, "content")
        self._browse_stack.set_visible_child_name("loading")
        self._sort_stack.connect("notify::visible-child-name", self._on_sort_visible)
        return self._browse_stack

    def _load_sorts(self):
        if self._sorts_loaded or self._loading_sorts:
            return
        self._loading_sorts = True
        self._browse_stack.set_visible_child_name("loading")

        def done(result):
            self._loading_sorts = False
            if isinstance(result, Exception):
                print(f"roblox-launcher: charts: {result}", file=sys.stderr)
                self._browse_stack.set_visible_child_name("error")
                return
            if not result:
                self._browse_stack.set_visible_child_name("error")
                return
            self._set_sorts(result)

        self._api_pool.submit(api.fetch_sorts, done)

    def _set_sorts(self, sorts):
        self._sorts_loaded = True
        for sort_id, title in sorts:
            view = GameGridView(self._api_pool, self._thumb_pool, self._open_game)
            view.set_empty_text("No games found", "Try refreshing later.")
            self._sort_views[sort_id] = view
            self._sort_stack.add_titled_with_icon(
                view,
                sort_id,
                title,
                SORT_ICONS.get(sort_id, DEFAULT_SORT_ICON),
            )
        self._browse_stack.set_visible_child_name("content")
        first_sort = sorts[0][0]
        self._sort_stack.set_visible_child_name(first_sort)
        if self._current_sort != first_sort:
            self._on_sort_visible(self._sort_stack, None)

    def _on_sort_visible(self, stack, _pspec):
        sort_id = stack.get_visible_child_name()
        if not sort_id:
            return
        self._current_sort = sort_id
        self._load_sort(sort_id)

    def _load_sort(self, sort_id):
        view = self._sort_views.get(sort_id)
        if view is None:
            return
        if sort_id in self._sort_cache:
            view.set_games(self._sort_cache[sort_id])
            return

        def store(games):
            self._sort_cache[sort_id] = games

        def retry():
            self._sort_cache.pop(sort_id, None)
            self._load_sort(sort_id)

        view.load(
            lambda: api.fetch_sort_games(sort_id),
            retry=retry,
            on_games=store,
        )


    def _update_header(self):
        self.back_button.set_visible(self._can_go_back())
        self.forward_button.set_visible(self._can_go_forward())
        self._header_stack.set_visible_child_name(
            "title" if self._page in ("game", "profile") else "search"
        )
        if self._page == "sections":
            row = self._nav_rows.get(self._section)
            if row is not None and self._nav_list.get_selected_row() is not row:
                self._nav_list.select_row(row)
        else:
            self._nav_list.unselect_all()

    def _on_nav_activated(self, _listbox, row):
        key = None
        for candidate, candidate_row in self._nav_rows.items():
            if candidate_row is row:
                key = candidate
                break
        if key is not None:
            self._show_section(key)

    def _show_section(self, name):
        if name in SIGNED_IN_SECTIONS and self._account is None:
            return
        self._cancel_search_timer()
        self._search_generation += 1
        if self.search_entry.get_text():
            self.search_entry.handler_block(self._search_changed_handler)
            self.search_entry.set_text("")
            self.search_entry.handler_unblock(self._search_changed_handler)
        self._back_stack = []
        self._forward_stack = []
        self._section = name
        self._page = "sections"
        self._outer_stack.set_visible_child_name("sections")
        self._sections_stack.set_visible_child_name(name)
        if self.search_entry is not None:
            self.search_entry.set_placeholder_text(
                "Search people and friends"
                if name in ("friends", "messages")
                else "Search games and people"
            )
        self._update_header()
        self._load_section(name)

    def _load_section(self, name):
        if name == "charts":
            if self._sorts_loaded and self._current_sort:
                self._load_sort(self._current_sort)
            else:
                self._load_sorts()
        elif name == "recommended":
            self._load_recommended()
        elif name == "favorites":
            self._load_favorites()
        elif name == "continue":
            self._load_continue()
        elif name == "friends":
            self._load_friends()
        elif name == "messages":
            self._load_messages()
        elif name == "recent":
            if self._recent_view is not None:
                self._recent_view.refresh()

    def _session_guarded(self, cookie, function):
        generation = self._session_generation

        def run():
            try:
                result = function()
            except api.HttpError as error:
                if error.status == 401 and cookie == self._cookie:
                    deliver(self._expire_session, cookie)
                raise
            if generation != self._session_generation:
                raise StaleRequest()
            return result

        return run

    def _load_recommended(self):
        view = self._recommended_view
        if self._recommended_cache is not None:
            view.set_games(self._recommended_cache)
            return
        if not self._cookie or not self._account:
            return
        cookie = self._cookie

        def store(games):
            self._recommended_cache = games

        def retry():
            self._recommended_cache = None
            self._load_recommended()

        view.load(
            self._session_guarded(cookie, lambda: api.fetch_recommended_games(cookie)),
            retry=retry,
            on_games=store,
        )

    def _load_favorites(self):
        view = self._favorites_view
        if self._favorites_cache is not None:
            view.set_games(self._favorites_cache)
            return
        if not self._cookie or not self._account:
            return
        cookie = self._cookie
        user_id = self._account["id"]

        def store(games):
            self._favorites_cache = games

        def retry():
            self._favorites_cache = None
            self._load_favorites()

        view.load(
            self._session_guarded(
                cookie, lambda: api.fetch_favorites(cookie, user_id)
            ),
            retry=retry,
            on_games=store,
        )

    def _load_continue(self):
        view = self._continue_view
        if self._continue_cache is not None:
            view.set_games(self._continue_cache)
            return
        if not self._cookie or not self._account:
            return
        cookie = self._cookie

        def store(games):
            self._continue_cache = games

        def retry():
            self._continue_cache = None
            self._load_continue()

        view.load(
            self._session_guarded(cookie, lambda: api.fetch_continue_games(cookie)),
            retry=retry,
            on_games=store,
        )

    def _load_friends(self):
        view = self._friends_view
        if self._friends_cache is not None:
            view.set_friends(self._friends_cache)
            return
        if not self._cookie or not self._account:
            return
        cookie = self._cookie
        user_id = self._account["id"]

        def store(friends):
            self._friends_cache = friends
            if self._game_view is not None:
                self._game_view.set_friends(friends)
            if self._search_view is not None:
                self._search_view.people.set_friends(friends)

        def retry():
            self._friends_cache = None
            self._load_friends()

        view.load(
            self._session_guarded(cookie, lambda: api.fetch_friends(cookie, user_id)),
            retry=retry,
            on_friends=store,
        )

    def _load_messages(self):
        if not self._cookie or not self._account:
            return
        self._messages_view.ensure_loaded(self._cookie, self._account["id"])

    def _ensure_friends(self, callback=None):
        if not self._cookie or not self._account:
            return
        if self._friends_cache is not None:
            if callback is not None:
                callback(self._friends_cache)
            return
        if callback is not None:
            self._friends_waiters.append(callback)
        if self._friends_loading:
            return
        self._friends_loading = True
        cookie = self._cookie
        user_id = self._account["id"]

        def done(result):
            self._friends_loading = False
            waiters = list(self._friends_waiters)
            self._friends_waiters = []
            if isinstance(result, Exception):
                if isinstance(result, StaleRequest):
                    return
                if isinstance(result, api.HttpError) and result.status == 401:
                    return
                print(f"roblox-launcher: friends: {result}", file=sys.stderr)
                for waiter in waiters:
                    waiter([])
                return
            self._friends_cache = result
            if self._game_view is not None:
                self._game_view.set_friends(result)
            if self._search_view is not None:
                self._search_view.people.set_friends(result)
            for waiter in waiters:
                waiter(result)

        self._api_pool.submit(
            self._session_guarded(cookie, lambda: api.fetch_friends(cookie, user_id)),
            done,
        )

    def _request_game_friends(self):
        if not self._cookie or not self._account:
            return

        def apply(friends):
            if self._game_view is not None:
                self._game_view.set_friends(friends)

        self._ensure_friends(apply)

    def _on_message_friend(self, friend_id, display_name):
        if not self._cookie or not self._account:
            return
        self._show_section("messages")
        self._messages_view.open_friend(friend_id, display_name)

    def _on_new_message(self):
        if not self._cookie or not self._account:
            return

        def show(friends):
            self._messages_view.set_friends(friends)
            self._messages_view.show_friend_picker()

        self._ensure_friends(show)

    def _snapshot(self):
        return {
            "page": self._page,
            "section": self._section,
            "game": self._current_game,
            "profile": (self._profile_user_id, self._profile_name),
            "query": self.search_entry.get_text()
            if self._page == "search"
            else "",
            "search_tab": self._search_view.current_page()
            if self._page == "search" and self._search_view is not None
            else "",
        }

    def _push_history(self):
        if self.window is None:
            return
        self._back_stack.append(self._snapshot())
        self._forward_stack.clear()

    def _is_friend(self, user_id):
        for friend in self._friends_cache or []:
            if friend.get("id") == user_id:
                return True
        return False

    def _can_go_back(self):
        if self._page == "sections" and self._section == "messages":
            if (
                self._messages_view is not None
                and self._messages_view.can_go_back()
            ):
                return True
        return bool(self._back_stack) or self._page in (
            "game",
            "profile",
            "search",
        )

    def _can_go_forward(self):
        return bool(self._forward_stack)

    def _clear_search_entry(self):
        if self.search_entry is not None and self.search_entry.get_text():
            self.search_entry.handler_block(self._search_changed_handler)
            self.search_entry.set_text("")
            self.search_entry.handler_unblock(self._search_changed_handler)

    def _set_search_entry(self, text):
        if self.search_entry is None:
            return
        self.search_entry.handler_block(self._search_changed_handler)
        self.search_entry.set_text(text or "")
        self.search_entry.handler_unblock(self._search_changed_handler)

    def _restore_snapshot(self, snapshot):
        page = snapshot.get("page") or "sections"
        if page == "sections":
            self._cancel_search_timer()
            self._search_generation += 1
            self._clear_search_entry()
            self._section = snapshot.get("section") or "charts"
            if self._section in SIGNED_IN_SECTIONS and self._account is None:
                self._section = "charts"
            self._page = "sections"
            self._outer_stack.set_visible_child_name("sections")
            self._sections_stack.set_visible_child_name(self._section)
            self._update_header()
            self._load_section(self._section)
        elif page == "search":
            query = snapshot.get("query") or ""
            if not query:
                self._restore_snapshot(
                    {"page": "sections", "section": self._section}
                )
                return
            self._page = "search"
            self._set_search_entry(query)
            self._outer_stack.set_visible_child_name("search")
            if self._search_view is not None and snapshot.get("search_tab") in (
                "games",
                "people",
            ):
                self._search_view.set_page(snapshot.get("search_tab"))
            self._update_header()
            self._cancel_search_timer()
            self._search_generation += 1
            self._search_view.show_loading(query)
            generation = self._search_generation
            self._search_timer = GLib.timeout_add(
                api.SEARCH_DEBOUNCE_MS,
                self._start_search,
                query,
                generation,
            )
        elif page == "game":
            game = snapshot.get("game")
            if not isinstance(game, dict) or not game.get("place_id"):
                self._restore_snapshot(
                    {"page": "sections", "section": self._section}
                )
                return
            self._show_game(game, reload=False)
        elif page == "profile":
            user_id, name_hint = snapshot.get("profile") or (None, "")
            if user_id is None:
                self._restore_snapshot(
                    {"page": "sections", "section": self._section}
                )
                return
            self._show_profile(user_id, name_hint)

    def _show_game(self, game, reload=True):
        self._current_game = game
        self._page = "game"
        self._header_title.set_text(game["name"])
        self._header_title.set_tooltip_text(game["name"])
        self._outer_stack.set_visible_child_name("game")
        self._update_header()
        key = (game.get("universe_id"), game.get("place_id"))
        if reload or self._game_view_key != key:
            self._game_view_key = key
            self._game_view.load(game, self._cookie)
            if self._cookie and self._account:
                self._request_game_friends()

    def _open_game(self, game):
        self._push_history()
        self._show_game(game, reload=True)

    def _show_profile(self, user_id, name_hint=""):
        self._profile_user_id = user_id
        self._profile_name = name_hint or "Profile"
        self._page = "profile"
        self._header_title.set_text(self._profile_name)
        self._header_title.set_tooltip_text(self._profile_name)
        self._outer_stack.set_visible_child_name("profile")
        self._update_header()
        self._profile_view.open(
            user_id,
            name_hint,
            cookie=self._cookie,
            can_message=bool(self._cookie and self._is_friend(user_id)),
        )

    def _on_profile_title(self, user_id, name):
        if self._page == "profile" and self._profile_user_id == user_id:
            self._profile_name = name
            self._header_title.set_text(name)
            self._header_title.set_tooltip_text(name)

    def _on_messages_state_changed(self):
        if self.window is not None and self._header_stack is not None:
            self._update_header()

    def _go_back(self):
        if (
            self._page == "sections"
            and self._section == "messages"
            and self._messages_view is not None
            and self._messages_view.go_back()
        ):
            self._update_header()
            return
        if self._back_stack:
            self._forward_stack.append(self._snapshot())
            self._restore_snapshot(self._back_stack.pop())
            return
        if self._page in ("game", "profile", "search"):
            self._show_section(self._section)

    def _go_forward(self):
        if not self._forward_stack:
            return
        self._back_stack.append(self._snapshot())
        self._restore_snapshot(self._forward_stack.pop())

    def _on_refresh(self, _button):
        if self._page == "profile":
            if self._profile_view is not None:
                self._profile_view.reload()
            return
        if self._page == "game":
            if self._current_game is not None:
                self._game_view.load(self._current_game, self._cookie)
            return
        if self._page == "search":
            query = self.search_entry.get_text().strip()
            if query:
                self._cancel_search_timer()
                self._search_generation += 1
                self._load_search(query)
            return
        if self._section == "charts":
            if not self._sorts_loaded:
                self._load_sorts()
                return
            current = self._current_sort
            if current:
                self._sort_cache.pop(current, None)
                self._load_sort(current)
        elif self._section == "recommended":
            self._recommended_cache = None
            self._load_recommended()
        elif self._section == "favorites":
            self._favorites_cache = None
            self._load_favorites()
        elif self._section == "continue":
            self._continue_cache = None
            self._load_continue()
        elif self._section == "friends":
            self._friends_cache = None
            self._load_friends()
        elif self._section == "messages":
            if self._cookie and self._account:
                self._messages_view.reload(self._cookie, self._account["id"])
        elif self._section == "recent":
            if self._recent_view is not None:
                self._recent_view.refresh()

    def _cancel_search_timer(self):
        if self._search_timer:
            GLib.source_remove(self._search_timer)
            self._search_timer = 0

    def _on_search_changed(self, entry):
        query = entry.get_text().strip()
        self._cancel_search_timer()
        self._search_generation += 1
        if not query:
            if self._page == "search":
                if self._back_stack:
                    target = self._back_stack.pop()
                    self._forward_stack.clear()
                    self._restore_snapshot(target)
                else:
                    self._show_section(self._section)
            return
        if self._page != "search":
            self._push_history()
            if self._search_view is not None:
                self._search_view.set_page(
                    "people"
                    if self._section in ("friends", "messages")
                    else "games"
                )
        self._page = "search"
        self._outer_stack.set_visible_child_name("search")
        self._update_header()
        self._search_view.show_loading(query)
        generation = self._search_generation
        self._search_timer = GLib.timeout_add(
            api.SEARCH_DEBOUNCE_MS,
            self._start_search,
            query,
            generation,
        )

    def _start_search(self, query, generation):
        self._search_timer = 0
        if generation != self._search_generation:
            return GLib.SOURCE_REMOVE
        self._load_search(query)
        return GLib.SOURCE_REMOVE

    def _load_search(self, query):
        if self._cookie and self._account:
            self._ensure_friends(self._on_search_friends_loaded)
            friends = self._friends_cache
        else:
            friends = []

        def retry():
            self._load_search(query)

        self._search_view.load(
            query, cookie=self._cookie, friends=friends, retry=retry
        )

    def _on_search_friends_loaded(self, friends):
        if self._search_view is not None:
            self._search_view.people.set_friends(friends)

    def _run_launcher(self, uri):
        try:
            if sys.platform == "win32":
                os.startfile(uri)
                return
            launcher = os.environ.get("ROBLOX_LAUNCHER", "nightcap")
            subprocess.Popen(
                [launcher, uri],
                stdin=subprocess.DEVNULL,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.DEVNULL,
                start_new_session=True,
            )
        except OSError as error:
            print(f"roblox-launcher: could not open game link: {error}", file=sys.stderr)
            if sys.platform == "win32":
                heading = "Could not open Roblox"
                body = "Install Roblox Player so roblox:// links open, then try again."
            else:
                heading = "Could not start Nightcap"
                body = (
                    "Nightcap must be installed and available as `nightcap` on your "
                    "PATH, or set ROBLOX_LAUNCHER to your launcher command."
                )
            dialog = Adw.AlertDialog(heading=heading, body=body)
            dialog.add_response("ok", "OK")
            dialog.present(self.window)

    def _on_profile(self, user_id, name_hint=""):
        if self.window is None:
            return
        self._push_history()
        self._show_profile(user_id, name_hint)

    def _toast(self, message):
        if self._toast_overlay is None:
            return
        toast = Adw.Toast.new(message)
        toast.set_timeout(2)
        self._toast_overlay.add_toast(toast)

    def _show_shortcuts(self):
        dialog = Adw.AlertDialog(
            heading="Keyboard shortcuts",
            body=(
                "Alt+Left, Backspace or Escape — Back\n"
                "Alt+Right — Forward\n"
                "Alt+1 to Alt+7 — Open sidebar sections\n"
                "Ctrl+F or Ctrl+K — Search games and people\n"
                "Ctrl+R or F5 — Refresh\n"
                "F1 — Show this help\n\n"
                "In Messages, Escape or Backspace closes a thread or picker."
            ),
        )
        dialog.add_response("ok", "Close")
        dialog.set_close_response("ok")
        dialog.present(self.window)

    def _on_play_place(self, place_id):
        self._run_launcher(f"roblox://experiences/start?placeId={place_id}")

    def _record_recent_server(self, place_id, game_id, access_code=None):
        current = self._current_game if isinstance(self._current_game, dict) else {}
        name = universe_id = creator = None
        if current.get("place_id") == place_id:
            name = current.get("name")
            universe_id = current.get("universe_id")
            creator = current.get("creator")
        try:
            api.record_recent_server(
                place_id,
                game_id,
                name=name,
                universe_id=universe_id,
                creator=creator,
                access_code=access_code,
            )
        except OSError as error:
            print(f"roblox-launcher: save recent server: {error}", file=sys.stderr)

    def _on_join_instance(self, place_id, game_id, access_code=None):
        params = {"placeId": place_id, "gameInstanceId": game_id}
        if access_code:
            params["accessCode"] = access_code
        self._record_recent_server(place_id, game_id, access_code)
        self._run_launcher(f"roblox://experiences/start?{urllib.parse.urlencode(params)}")

    def _on_toggle_favorite(self, universe_id, desired, callback):
        cookie = self._cookie
        if not cookie or not self._account:
            self._show_message(
                "Sign in to save favorites",
                "Sign in to Roblox from the sidebar, then refresh this game.",
            )
            callback(False)
            return

        def done(result):
            if isinstance(result, Exception):
                callback(False)
                if isinstance(result, StaleRequest):
                    return
                if isinstance(result, api.HttpError) and result.status == 401:
                    return
                print(f"roblox-launcher: favorite: {result}", file=sys.stderr)
                self._show_message(
                    "Could not update favorites",
                    "Check your connection and try again.",
                )
                return
            self._favorites_cache = None
            callback(True)

        self._api_pool.submit(
            self._session_guarded(
                cookie,
                lambda: api.set_game_favorited(cookie, universe_id, desired),
            ),
            done,
        )

    def _on_key_pressed(self, _controller, keyval, _keycode, state):
        ctrl = bool(state & Gdk.ModifierType.CONTROL_MASK)
        alt = bool(state & Gdk.ModifierType.ALT_MASK)
        shift = bool(state & Gdk.ModifierType.SHIFT_MASK)
        if alt and not ctrl and keyval == Gdk.KEY_Left:
            self._go_back()
            return True
        if alt and not ctrl and keyval == Gdk.KEY_Right:
            self._go_forward()
            return True
        if alt and not ctrl and not shift:
            digits = {
                Gdk.KEY_1: 0,
                Gdk.KEY_2: 1,
                Gdk.KEY_3: 2,
                Gdk.KEY_4: 3,
                Gdk.KEY_5: 4,
                Gdk.KEY_6: 5,
                Gdk.KEY_7: 6,
            }
            if keyval in digits:
                item = NAV_ITEMS[digits[keyval]]
                key = item[0]
                row = self._nav_rows.get(key)
                if row is not None and row.get_visible():
                    self._show_section(key)
                    return True
        if ctrl and not alt and keyval in (
            Gdk.KEY_f,
            Gdk.KEY_F,
            Gdk.KEY_k,
            Gdk.KEY_K,
        ):
            if self.search_entry is not None:
                self.search_entry.grab_focus()
                self.search_entry.set_position(-1)
                self.search_entry.select_region(0, -1)
            return True
        if (ctrl and keyval in (Gdk.KEY_r, Gdk.KEY_R)) or keyval == Gdk.KEY_F5:
            self._on_refresh(None)
            return True
        if keyval == Gdk.KEY_F1:
            self._show_shortcuts()
            return True
        if keyval == Gdk.KEY_Escape:
            if self._can_go_back():
                self._go_back()
                return True
            return False
        if keyval == Gdk.KEY_BackSpace and not ctrl and not alt and not shift:
            focus = self.window.get_focus() if self.window is not None else None
            if not isinstance(focus, (Gtk.Editable, Gtk.TextView)):
                if self._can_go_back():
                    self._go_back()
                    return True
        return False


    def _on_sign_in_clicked(self, _button):
        self._show_sign_in_dialog()

    def _show_sign_in_dialog(self):
        dialog = Adw.AlertDialog(
            heading="Sign in to Roblox",
            body=(
                "Open roblox.com in your browser and sign in. Open the developer "
                "tools (F12), go to Application → Cookies → https://www.roblox.com, "
                "copy the value of .ROBLOSECURITY and paste it here.\n\n"
                "The cookie gives full access to your account. It is saved only on "
                "this computer in a file only you can read. Sign Out removes it and "
                "leaves your browser signed in."
            ),
        )
        entry = Gtk.Entry()
        entry.set_placeholder_text(".ROBLOSECURITY cookie")
        entry.set_hexpand(True)
        dialog.set_extra_child(entry)
        dialog.add_response("cancel", "Cancel")
        dialog.add_response("signin", "Sign In")
        dialog.set_response_appearance("signin", Adw.ResponseAppearance.SUGGESTED)
        dialog.set_default_response("signin")
        dialog.set_close_response("cancel")
        dialog.connect("response", self._on_sign_in_response, entry)
        entry.connect("activate", self._submit_sign_in, dialog, entry)
        dialog.set_focus(entry)
        dialog.present(self.window)

    def _submit_sign_in(self, _entry, dialog, entry):
        dialog.close()
        self._on_sign_in_response(dialog, "signin", entry)

    def _on_sign_in_response(self, _dialog, response, entry):
        if response != "signin":
            return
        cookie = api.normalize_cookie(entry.get_text())
        if cookie is None:
            self._show_message(
                "Cookie not recognized",
                "Copy the .ROBLOSECURITY value again from your browser's cookie list.",
            )
            return
        self._sign_in_with_cookie(cookie)

    def _show_message(self, heading, body):
        dialog = Adw.AlertDialog(heading=heading, body=body)
        dialog.add_response("ok", "OK")
        dialog.present(self.window)

    def _sign_in_with_cookie(self, cookie):
        self._session_generation += 1
        generation = self._session_generation
        self._account_state = "checking"
        self._account_note = None
        self._render_account()
        self._update_nav_visibility()

        def done(result):
            if generation != self._session_generation:
                return
            if isinstance(result, api.HttpError) and result.status == 401:
                self._account_state = "signed_out"
                self._account_note = (
                    "Roblox did not accept that cookie. Copy it again from a signed-in tab."
                )
                self._render_account()
                self._update_nav_visibility()
                return
            if isinstance(result, Exception):
                print(f"roblox-launcher: sign-in: {result}", file=sys.stderr)
                self._account_state = "signed_out"
                self._account_note = (
                    "Could not reach Roblox. Check your connection and try again."
                )
                self._render_account()
                self._update_nav_visibility()
                return
            try:
                api.save_cookie(cookie)
            except OSError as error:
                print(
                    f"roblox-launcher: could not save session: {error}",
                    file=sys.stderr,
                )
                self._show_message(
                    "Could not save sign-in",
                    "You are signed in for this session, but the cookie could not be saved. "
                    "It will be gone after you close the app.",
                )
            self._cookie = cookie
            self._apply_account(result)

        self._api_pool.submit(lambda: api.fetch_account(cookie), done)

    def _restore_session(self):
        cookie = self._cookie
        self._session_generation += 1
        generation = self._session_generation
        self._account_state = "checking"
        self._account_note = None
        self._render_account()

        def done(result):
            if generation != self._session_generation:
                return
            if isinstance(result, api.HttpError) and result.status == 401:
                api.clear_cookie()
                self._cookie = None
                self._account = None
                self._account_state = "signed_out"
                self._account_note = "Your saved sign-in expired. Sign in again."
                self._render_account()
                self._update_nav_visibility()
                return
            if isinstance(result, Exception):
                print(f"roblox-launcher: session check: {result}", file=sys.stderr)
                self._account_state = "signed_out"
                self._account_note = (
                    "Could not check your saved sign-in. Sign in again if this continues."
                )
                self._render_account()
                self._update_nav_visibility()
                return
            self._apply_account(result)

        self._api_pool.submit(lambda: api.fetch_account(cookie), done)

    def _reset_user_state(self):
        self._recommended_cache = None
        self._favorites_cache = None
        self._continue_cache = None
        self._friends_cache = None
        self._friends_loading = False
        self._friends_waiters = []
        if self._messages_view is not None:
            self._messages_view.reset()
        if self._game_view is not None:
            self._game_view.set_friends([])
        if self._search_view is not None:
            self._search_view.people.set_friends([])

    def _apply_account(self, account):
        self._account = account
        self._account_state = "signed_in"
        self._account_note = None
        self._reset_user_state()
        self._render_account()
        self._update_nav_visibility()
        if (
            self._section == "recent"
            and self._page == "sections"
            and self._recent_view is not None
        ):
            self._recent_view.refresh()

    def _on_sign_out_clicked(self, _button):
        self._session_generation += 1
        self._cookie = None
        self._account = None
        api.clear_cookie()
        self._account_state = "signed_out"
        self._account_note = None
        self._reset_user_state()
        self._render_account()
        self._update_nav_visibility()
        if self._section != "charts" and self._page == "sections":
            self._show_section("charts")
        if self._page == "game" and self._current_game is not None:
            self._game_view.load(self._current_game, None)
        if self._page == "profile" and self._profile_view is not None:
            self._profile_view.open(
                self._profile_user_id,
                self._profile_name,
                cookie=None,
                can_message=False,
                force=True,
            )

    def _expire_session(self, failed_cookie):
        if failed_cookie is not None and failed_cookie != self._cookie:
            return
        api.clear_cookie()
        self._cookie = None
        self._session_generation += 1
        self._account = None
        self._account_state = "signed_out"
        self._account_note = "Your Roblox sign-in expired. Sign in again."
        self._reset_user_state()
        if self._account_box is not None:
            self._render_account()
            self._update_nav_visibility()
        if (
            self._section != "charts"
            and self._page == "sections"
            and self.window is not None
        ):
            self._show_section("charts")
        if self._page == "game" and self._current_game is not None:
            self._game_view.load(self._current_game, None)
        if self._page == "profile" and self._profile_view is not None:
            self._profile_view.open(
                self._profile_user_id,
                self._profile_name,
                cookie=None,
                can_message=False,
                force=True,
            )


def main():
    app = RobloxLauncher()
    return app.run(sys.argv)


if __name__ == "__main__":
    sys.exit(main())
