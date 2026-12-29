# Roblox web endpoints, cookie storage and data parsing for Roblox Launcher.
# Background: docs/gaming.md

import hashlib
import json
import os
import sys
import tempfile
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
import uuid
from datetime import datetime, timezone

APP_ID = "dev.local.RobloxLauncher"
APP_NAME = "roblox-launcher"
SORTS_URL = "https://apis.roblox.com/explore-api/v1/get-sorts"
SORT_CONTENT_URL = "https://apis.roblox.com/explore-api/v1/get-sort-content"
SEARCH_URL = "https://apis.roblox.com/search-api/omni-search"
RECOMMENDATION_URL = "https://apis.roblox.com/discovery-api/omni-recommendation"
THUMBNAILS_URL = "https://thumbnails.roblox.com/v1/games/multiget/thumbnails"
ASSET_THUMBNAILS_URL = "https://thumbnails.roblox.com/v1/assets"
HEADSHOTS_URL = "https://thumbnails.roblox.com/v1/users/avatar-headshot"
AUTHENTICATED_URL = "https://users.roblox.com/v1/users/authenticated"
USERS_URL = "https://users.roblox.com/v1/users"
USER_URL = "https://users.roblox.com/v1/users/{user_id}"
USER_AVATAR_URL = "https://thumbnails.roblox.com/v1/users/avatar"
USER_AVATAR_DETAIL_URL = "https://avatar.roblox.com/v1/users/{user_id}/avatar"
USER_GROUPS_URL = "https://groups.roblox.com/v2/users/{user_id}/groups/roles"
PROFILE_PLATFORM_URL = "https://apis.roblox.com/profile-platform-api/v1/profiles/get"
PROFILE_INSIGHTS_URL = (
    "https://apis.roblox.com/profile-insights-api/v1/multiProfileInsights"
)
FRIEND_COUNT_URL = "https://friends.roblox.com/v1/users/{user_id}/friends/count"
FOLLOWER_COUNT_URL = (
    "https://friends.roblox.com/v1/users/{user_id}/followers/count"
)
FOLLOWING_COUNT_URL = (
    "https://friends.roblox.com/v1/users/{user_id}/followings/count"
)
ROVALRA_SERVERS_URL = "https://apis.rovalra.com/v1/servers/details"
CURRENCY_URL = "https://economy.roblox.com/v1/users/{user_id}/currency"
FAVORITES_URL = "https://games.roblox.com/v2/users/{user_id}/favorite/games"
FRIENDS_URL = "https://friends.roblox.com/v1/users/{user_id}/friends"
FRIENDS_FIND_URL = "https://friends.roblox.com/v1/users/{user_id}/friends/find"
USER_SEARCH_URL = "https://users.roblox.com/v1/users/search"
PLACES_URL = "https://develop.roblox.com/v1/universes/{universe_id}/places"
USER_OUTFITS_URL = "https://avatar.roblox.com/v1/users/{user_id}/outfits"
OUTFIT_THUMBNAILS_URL = "https://thumbnails.roblox.com/v1/users/outfits"
PRESENCE_URL = "https://presence.roblox.com/v1/presence/users"
GAME_DETAILS_URL = "https://games.roblox.com/v1/games"
VOTES_URL = "https://games.roblox.com/v1/games/votes"
GAME_MEDIA_URL = "https://games.roblox.com/v2/games/{universe_id}/media"
FAVORITE_STATE_URL = "https://games.roblox.com/v1/games/{universe_id}/favorites"
SERVERS_URL = "https://games.roblox.com/v1/games/{place_id}/servers/Public"
PRIVATE_SERVERS_URL = "https://games.roblox.com/v1/games/{place_id}/private-servers"
BADGES_URL = "https://badges.roblox.com/v1/universes/{universe_id}/badges"
GAMEJOIN_URL = "https://gamejoin.roblox.com/v1/join-game-instance"
PLACE_UNIVERSE_URL = "https://apis.roblox.com/universes/v1/places/{place_id}/universe"
CHAT_API_URL = "https://apis.roblox.com/platform-chat-api/v1"
MAX_GAMES = 30
MAX_SORT_GAMES = 100
MAX_HOME_GAMES = 100
MAX_FAVORITES = 100
MAX_FRIENDS = 300
MAX_BADGES = 50
SERVER_PAGE_LIMIT = 100
MAX_SERVERS_LOAD_ALL = 200
SERVER_REQUESTS_PER_WINDOW = 3
SERVER_WINDOW_SECONDS = 60.0
SERVER_LOCATION_CHUNK = 50
CHAT_PAGE_SIZE = 30
MAX_MESSAGE_LENGTH = 500
MAX_ID = 9007199254740991
THUMBNAIL_SIZE = "384x216"
BANNER_SIZE = "768x432"
SCREENSHOT_SIZE = "768x432"
HEADSHOT_SIZE = "150x150"
PROFILE_AVATAR_SIZE = "420x420"
PROFILE_MAX_WEARING = 30
PROFILE_MAX_GROUPS = 30
PROFILE_MAX_FAVORITES = 6
PROFILE_MAX_OUTFITS = 8
MAX_PLACES = 100
MAX_RECENT_SERVERS = 20
BADGE_ICON_SIZE = "150x150"
SEARCH_DEBOUNCE_MS = 300
RECOMMENDED_TOPIC_ID = 100000000
CONTINUE_TOPIC_ID = 100000003
USER_AGENT = "Mozilla/5.0 (X11; Linux x86_64) RobloxLauncher/2.4"


def _xdg_dir(variable, fallback):
    base = os.environ.get(variable, "")
    if not os.path.isabs(base):
        base = os.path.join(os.path.expanduser("~"), fallback)
    return os.path.join(base, APP_NAME)


CACHE_DIR = _xdg_dir("XDG_CACHE_HOME", ".cache")
THUMBNAIL_CACHE = os.path.join(CACHE_DIR, "thumbs")
CONFIG_DIR = _xdg_dir("XDG_CONFIG_HOME", ".config")
SESSION_FILE = os.path.join(CONFIG_DIR, "session.json")
SETTINGS_FILE = os.path.join(CONFIG_DIR, "settings.json")
RECENT_SERVERS_FILE = os.path.join(CONFIG_DIR, "recent_servers.json")


class HttpError(Exception):
    def __init__(self, status, retry_after=None):
        self.status = status
        self.retry_after = retry_after
        super().__init__(f"Roblox returned HTTP {status}")


class RateLimitError(Exception):
    def __init__(self, retry_after):
        self.retry_after = max(float(retry_after), 1.0)
        super().__init__(
            f"Roblox rate limit; retry in {int(self.retry_after) + 1} seconds"
        )


def retry_after_seconds(headers):
    if headers is None:
        return None
    for name in ("Retry-After", "X-RateLimit-Reset", "x-ratelimit-reset"):
        raw = headers.get(name)
        if raw is None:
            continue
        try:
            seconds = float(str(raw).split(",")[0].strip())
        except ValueError:
            continue
        if seconds > 0:
            return seconds
    return None


# Roblox allows three server-list requests per IP per 60 s window. Track them
# here so quick refreshes show a wait instead of forcing another HTTP 429.
_server_limit_lock = threading.Lock()
_server_call_times = []
_server_blocked_until = 0.0
_recent_lock = threading.Lock()


def _server_limit_wait(now):
    if now < _server_blocked_until:
        return _server_blocked_until - now
    cutoff = now - SERVER_WINDOW_SECONDS
    while _server_call_times and _server_call_times[0] <= cutoff:
        _server_call_times.pop(0)
    if len(_server_call_times) >= SERVER_REQUESTS_PER_WINDOW:
        return _server_call_times[0] + SERVER_WINDOW_SECONDS - now
    return 0.0


def normalize_cookie(raw):
    if not isinstance(raw, str):
        return None
    value = raw.strip().strip('"').strip("'")
    if ".ROBLOSECURITY=" in value:
        value = value.split(".ROBLOSECURITY=", 1)[1]
    elif value.startswith("ROBLOSECURITY="):
        value = value.split("=", 1)[1]
    value = value.split(";", 1)[0].strip().strip('"').strip("'")
    if not value or len(value) > 8192:
        return None
    if any(ch.isspace() or ord(ch) < 32 or ord(ch) == 127 for ch in value):
        return None
    return value


def load_cookie():
    try:
        with open(SESSION_FILE, "r", encoding="utf-8") as handle:
            data = json.load(handle)
    except (OSError, ValueError):
        return None
    if not isinstance(data, dict):
        return None
    return normalize_cookie(data.get("cookie"))


def save_cookie(cookie):
    directory = os.path.dirname(SESSION_FILE)
    os.makedirs(directory, mode=0o700, exist_ok=True)
    try:
        os.chmod(directory, 0o700)
    except OSError:
        pass
    descriptor, temporary = tempfile.mkstemp(dir=directory, suffix=".tmp")
    try:
        os.fchmod(descriptor, 0o600)
        with os.fdopen(descriptor, "w", encoding="utf-8") as handle:
            json.dump({"cookie": cookie}, handle)
            handle.write("\n")
        os.replace(temporary, SESSION_FILE)
        os.chmod(SESSION_FILE, 0o600)
    except BaseException:
        try:
            os.unlink(temporary)
        except OSError:
            pass
        raise


def clear_cookie():
    try:
        os.unlink(SESSION_FILE)
    except OSError:
        pass


def load_settings():
    try:
        with open(SETTINGS_FILE, "r", encoding="utf-8") as handle:
            data = json.load(handle)
    except (OSError, ValueError):
        data = {}
    if not isinstance(data, dict):
        data = {}
    region = data.get("preferred_region")
    if not isinstance(region, str) or not region.strip():
        region = None
    else:
        region = region.strip()
    return {"preferred_region": region}


def save_settings(settings):
    os.makedirs(CONFIG_DIR, mode=0o700, exist_ok=True)
    try:
        os.chmod(CONFIG_DIR, 0o700)
    except OSError:
        pass
    data = {"preferred_region": None}
    if isinstance(settings, dict):
        region = settings.get("preferred_region")
        if isinstance(region, str) and region.strip():
            data["preferred_region"] = region.strip()
    descriptor, temporary = tempfile.mkstemp(dir=CONFIG_DIR, suffix=".tmp")
    try:
        os.fchmod(descriptor, 0o600)
        with os.fdopen(descriptor, "w", encoding="utf-8") as handle:
            json.dump(data, handle)
            handle.write("\n")
        os.replace(temporary, SETTINGS_FILE)
        os.chmod(SETTINGS_FILE, 0o600)
    except BaseException:
        try:
            os.unlink(temporary)
        except OSError:
            pass
        raise


def _server_id_text(value):
    if not isinstance(value, str):
        return None
    text = value.strip()
    if not text or len(text) > 64:
        return None
    if any(not (ch.isalnum() or ch in "-_") for ch in text):
        return None
    return text


def _access_code_text(value):
    if not isinstance(value, str):
        return None
    text = value.strip()
    if not text or len(text) > 128:
        return None
    if any(not (ch.isalnum() or ch in "-_") for ch in text):
        return None
    return text


def _short_text(value, limit=256):
    if not isinstance(value, str):
        return None
    text = value.strip()
    return text[:limit] if text else None


def _clean_recent_entry(item):
    if not isinstance(item, dict):
        return None
    place_id = positive_int(item.get("place_id"))
    job_id = _server_id_text(item.get("job_id") or item.get("game_id"))
    if place_id is None or job_id is None:
        return None
    played = item.get("last_played")
    if isinstance(played, bool) or not isinstance(played, (int, float)):
        played = 0
    entry = {
        "place_id": place_id,
        "job_id": job_id,
        "last_played": max(int(played), 0),
    }
    for key in ("name", "creator", "region"):
        text = _short_text(item.get(key))
        if text:
            entry[key] = text
    universe_id = positive_int(item.get("universe_id"))
    if universe_id is not None:
        entry["universe_id"] = universe_id
    access_code = _access_code_text(item.get("access_code"))
    if access_code:
        entry["access_code"] = access_code
    return entry


def load_recent_servers():
    try:
        with open(RECENT_SERVERS_FILE, "r", encoding="utf-8") as handle:
            data = json.load(handle)
    except (OSError, ValueError):
        return []
    items = data.get("servers") if isinstance(data, dict) else data
    if not isinstance(items, list):
        return []
    entries = []
    seen = set()
    for item in items:
        entry = _clean_recent_entry(item)
        if entry is None:
            continue
        key = (entry["place_id"], entry["job_id"])
        if key in seen:
            continue
        seen.add(key)
        entries.append(entry)
    entries.sort(key=lambda entry: entry.get("last_played", 0), reverse=True)
    return entries[:MAX_RECENT_SERVERS]


def _save_recent_servers(entries):
    os.makedirs(CONFIG_DIR, mode=0o700, exist_ok=True)
    try:
        os.chmod(CONFIG_DIR, 0o700)
    except OSError:
        pass
    descriptor, temporary = tempfile.mkstemp(dir=CONFIG_DIR, suffix=".tmp")
    try:
        os.fchmod(descriptor, 0o600)
        with os.fdopen(descriptor, "w", encoding="utf-8") as handle:
            json.dump({"servers": entries[:MAX_RECENT_SERVERS]}, handle)
            handle.write("\n")
        os.replace(temporary, RECENT_SERVERS_FILE)
        os.chmod(RECENT_SERVERS_FILE, 0o600)
    except BaseException:
        try:
            os.unlink(temporary)
        except OSError:
            pass
        raise


def record_recent_server(
    place_id,
    job_id,
    name=None,
    universe_id=None,
    creator=None,
    region=None,
    access_code=None,
    now=None,
):
    place_id = positive_int(place_id)
    job_id = _server_id_text(job_id)
    if place_id is None or job_id is None:
        return None
    with _recent_lock:
        entries = load_recent_servers()
        previous = None
        kept = []
        for entry in entries:
            if entry["place_id"] == place_id and entry["job_id"] == job_id:
                previous = entry
            else:
                kept.append(entry)
        stamp = time.time() if now is None else now
        if isinstance(stamp, bool) or not isinstance(stamp, (int, float)):
            stamp = time.time()
        entry = {
            "place_id": place_id,
            "job_id": job_id,
            "last_played": max(int(stamp), 0),
        }
        old = previous or {}
        values = (
            ("name", _short_text(name) or old.get("name")),
            ("creator", _short_text(creator) or old.get("creator")),
            ("region", _short_text(region) or old.get("region")),
            (
                "universe_id",
                positive_int(universe_id) or old.get("universe_id"),
            ),
            (
                "access_code",
                _access_code_text(access_code) or old.get("access_code"),
            ),
        )
        for key, value in values:
            if value is not None:
                entry[key] = value
        kept.insert(0, entry)
        kept.sort(key=lambda item: item.get("last_played", 0), reverse=True)
        _save_recent_servers(kept)
    return entry


def clear_recent_servers():
    with _recent_lock:
        try:
            os.unlink(RECENT_SERVERS_FILE)
        except FileNotFoundError:
            pass


def decode_json(payload):
    try:
        return json.loads(payload)
    except ValueError as error:
        raise ValueError("Roblox returned invalid data") from error


def open_json(request, timeout, allow_empty=False):
    with urllib.request.urlopen(request, timeout=timeout) as response:
        if response.status != 200:
            raise HttpError(response.status)
        payload = response.read()
    if allow_empty and not payload.strip():
        return None
    return decode_json(payload)


def http_get_json(url, cookie=None, timeout=20):
    headers = {
        "User-Agent": USER_AGENT,
        "Accept": "application/json",
        "Origin": "https://www.roblox.com",
        "Referer": "https://www.roblox.com/",
    }
    if cookie:
        headers["Cookie"] = ".ROBLOSECURITY=" + cookie
    request = urllib.request.Request(url, headers=headers)
    try:
        return open_json(request, timeout)
    except urllib.error.HTTPError as error:
        raise HttpError(
            error.code, retry_after_seconds(error.headers)
        ) from None


def http_post_json(
    url, body, cookie=None, timeout=20, allow_empty=False, extra_headers=None
):
    payload = json.dumps(body).encode("utf-8")
    csrf = None
    for attempt in range(2):
        headers = {
            "User-Agent": USER_AGENT,
            "Accept": "application/json",
            "Content-Type": "application/json",
            "Origin": "https://www.roblox.com",
            "Referer": "https://www.roblox.com/",
        }
        if extra_headers:
            headers.update(extra_headers)
        if cookie:
            headers["Cookie"] = ".ROBLOSECURITY=" + cookie
        if csrf:
            headers["X-CSRF-Token"] = csrf
        request = urllib.request.Request(
            url, data=payload, headers=headers, method="POST"
        )
        try:
            return open_json(request, timeout, allow_empty=allow_empty)
        except urllib.error.HTTPError as error:
            token = error.headers.get("x-csrf-token") if error.headers else None
            if error.code == 403 and attempt == 0 and token:
                csrf = token
                continue
            raise HttpError(
                error.code, retry_after_seconds(error.headers)
            ) from None
    raise HttpError(403)


def session_id():
    return str(int(time.time() * 1000))


def new_session_uuid():
    return str(uuid.uuid4())


def positive_int(value):
    if isinstance(value, bool):
        return None
    if isinstance(value, (int, float)):
        if value == int(value) and 0 < value <= MAX_ID:
            return int(value)
    elif isinstance(value, str) and value.isdigit():
        number = int(value)
        if 0 < number <= MAX_ID:
            return number
    return None


def count(value):
    if isinstance(value, bool):
        return 0
    try:
        return max(int(value), 0)
    except (TypeError, ValueError):
        return 0


def format_count(value):
    if value >= 1_000_000_000:
        return f"{value / 1_000_000_000:.1f}B"
    if value >= 1_000_000:
        return f"{value / 1_000_000:.1f}M"
    if value >= 1_000:
        return f"{value / 1_000:.1f}K"
    return str(value)


def normalize_game(item, with_creator):
    if not isinstance(item, dict) or item.get("isSponsored") is True:
        return None
    place_id = positive_int(item.get("rootPlaceId"))
    name = item.get("name")
    if place_id is None or not isinstance(name, str) or not name.strip():
        return None
    creator = None
    if with_creator:
        raw_creator = item.get("creatorName")
        if isinstance(raw_creator, str) and raw_creator.strip():
            creator = raw_creator.strip()
    return {
        "place_id": place_id,
        "universe_id": positive_int(item.get("universeId")),
        "name": name.strip(),
        "players": count(item.get("playerCount")),
        "creator": creator,
    }


def parse_sorts(data):
    if not isinstance(data, dict) or not isinstance(data.get("sorts"), list):
        raise ValueError("unexpected chart list from Roblox")
    result = []
    for item in data["sorts"]:
        if not isinstance(item, dict) or item.get("contentType") != "Games":
            continue
        sort_id = item.get("sortId")
        title = item.get("sortDisplayName")
        if isinstance(sort_id, str) and sort_id and isinstance(title, str) and title:
            result.append((sort_id, title))
    return result


def parse_sort_games(data):
    if not isinstance(data, dict) or not isinstance(data.get("games"), list):
        raise ValueError("unexpected chart games from Roblox")
    games = []
    seen = set()
    for item in data["games"]:
        if len(games) >= MAX_SORT_GAMES:
            break
        game = normalize_game(item, with_creator=False)
        if game is None or game["place_id"] in seen:
            continue
        seen.add(game["place_id"])
        games.append(game)
    return games


def parse_search(data):
    if not isinstance(data, dict) or not isinstance(data.get("searchResults"), list):
        raise ValueError("unexpected search results from Roblox")
    games = []
    seen = set()
    for group in data["searchResults"]:
        if len(games) >= MAX_GAMES:
            break
        if not isinstance(group, dict) or group.get("contentGroupType") != "Game":
            continue
        contents = group.get("contents")
        if not isinstance(contents, list):
            continue
        for item in contents:
            if len(games) >= MAX_GAMES:
                break
            game = normalize_game(item, with_creator=True)
            if game is None or game["place_id"] in seen:
                continue
            seen.add(game["place_id"])
            games.append(game)
    return games


def parse_thumbnails(data):
    result = {}
    if not isinstance(data, dict) or not isinstance(data.get("data"), list):
        return result
    for item in data["data"]:
        if not isinstance(item, dict) or item.get("error"):
            continue
        universe_id = positive_int(item.get("universeId"))
        thumbnails = item.get("thumbnails")
        if universe_id is None or not isinstance(thumbnails, list):
            continue
        for thumbnail in thumbnails:
            if (
                isinstance(thumbnail, dict)
                and thumbnail.get("state") == "Completed"
                and isinstance(thumbnail.get("imageUrl"), str)
                and thumbnail["imageUrl"]
            ):
                result[universe_id] = thumbnail["imageUrl"]
                break
    return result


def parse_completed_images(data):
    result = {}
    if not isinstance(data, dict) or not isinstance(data.get("data"), list):
        return result
    for item in data["data"]:
        if not isinstance(item, dict) or item.get("state") != "Completed":
            continue
        target = positive_int(item.get("targetId"))
        url = item.get("imageUrl")
        if target is not None and isinstance(url, str) and url:
            result[target] = url
    return result


def fetch_sorts():
    params = urllib.parse.urlencode({"sessionId": session_id()})
    return parse_sorts(http_get_json(f"{SORTS_URL}?{params}"))


def fetch_sort_games(sort_id):
    params = urllib.parse.urlencode(
        {
            "sessionId": session_id(),
            "sortId": sort_id,
            "device": "computer",
            "pageToken": "",
        }
    )
    return parse_sort_games(http_get_json(f"{SORT_CONTENT_URL}?{params}"))


def fetch_search(query):
    params = urllib.parse.urlencode(
        {
            "searchQuery": query,
            "sessionId": session_id(),
            "pageType": "all",
        }
    )
    return parse_search(http_get_json(f"{SEARCH_URL}?{params}"))


def parse_user_search(data):
    if not isinstance(data, dict) or not isinstance(data.get("data"), list):
        raise ValueError("unexpected user search results from Roblox")
    users = []
    seen = set()
    for item in data["data"]:
        if not isinstance(item, dict):
            continue
        user_id = positive_int(item.get("id"))
        name = item.get("name")
        if user_id is None or not isinstance(name, str) or not name.strip():
            continue
        if user_id in seen:
            continue
        seen.add(user_id)
        display = item.get("displayName")
        users.append(
            {
                "id": user_id,
                "name": name.strip(),
                "display_name": display.strip()
                if isinstance(display, str) and display.strip()
                else name.strip(),
                "verified": item.get("hasVerifiedBadge") is True,
            }
        )
        if len(users) >= 10:
            break
    return users


def fetch_user_search(query, cookie=None):
    params = urllib.parse.urlencode(
        {"keyword": query, "limit": 10, "sessionId": session_id()}
    )
    return parse_user_search(
        http_get_json(f"{USER_SEARCH_URL}?{params}", cookie=cookie, timeout=15)
    )


def fetch_thumbnail_urls(universe_ids, size=THUMBNAIL_SIZE):
    result = {}
    unique = [uid for uid in dict.fromkeys(universe_ids) if uid]
    for start in range(0, len(unique), 50):
        chunk = unique[start : start + 50]
        params = urllib.parse.urlencode(
            {
                "universeIds": ",".join(str(uid) for uid in chunk),
                "size": size,
                "format": "Png",
                "isCircular": "false",
            }
        )
        try:
            data = http_get_json(f"{THUMBNAILS_URL}?{params}")
        except Exception as error:
            print(f"roblox-launcher: thumbnails: {error}", file=sys.stderr)
            continue
        result.update(parse_thumbnails(data))
    return result


def fetch_headshot_urls(user_ids):
    result = {}
    unique = [uid for uid in dict.fromkeys(user_ids) if uid]
    for start in range(0, len(unique), 100):
        chunk = unique[start : start + 100]
        params = urllib.parse.urlencode(
            {
                "userIds": ",".join(str(uid) for uid in chunk),
                "size": HEADSHOT_SIZE,
                "format": "Png",
                "isCircular": "true",
            }
        )
        try:
            data = http_get_json(f"{HEADSHOTS_URL}?{params}")
        except Exception as error:
            print(f"roblox-launcher: headshots: {error}", file=sys.stderr)
            continue
        result.update(parse_completed_images(data))
    return result


def fetch_users_by_ids(user_ids):
    profiles = {}
    unique = [uid for uid in dict.fromkeys(user_ids) if uid]
    for start in range(0, len(unique), 100):
        chunk = unique[start : start + 100]
        data = http_post_json(USERS_URL, {"userIds": chunk, "excludeBannedUsers": True})
        if not isinstance(data, dict) or not isinstance(data.get("data"), list):
            raise ValueError("unexpected user list from Roblox")
        for item in data["data"]:
            if not isinstance(item, dict):
                continue
            user_id = positive_int(item.get("id"))
            name = item.get("name")
            if user_id is None or not isinstance(name, str) or not name:
                continue
            display = item.get("displayName")
            profiles[user_id] = {
                "id": user_id,
                "name": name,
                "display_name": display.strip()
                if isinstance(display, str) and display.strip()
                else name,
            }
    return profiles


def fetch_authenticated(cookie):
    data = http_get_json(AUTHENTICATED_URL, cookie=cookie)
    if not isinstance(data, dict):
        raise ValueError("unexpected account data from Roblox")
    user_id = positive_int(data.get("id"))
    name = data.get("name")
    if user_id is None or not isinstance(name, str) or not name:
        raise ValueError("unexpected account data from Roblox")
    display = data.get("displayName")
    return {
        "id": user_id,
        "name": name,
        "display_name": display.strip()
        if isinstance(display, str) and display.strip()
        else name,
    }


def fetch_account(cookie):
    account = fetch_authenticated(cookie)
    account["robux"] = None
    try:
        currency = http_get_json(CURRENCY_URL.format(user_id=account["id"]), cookie=cookie)
        robux = currency.get("robux") if isinstance(currency, dict) else None
        if isinstance(robux, int) and not isinstance(robux, bool):
            account["robux"] = robux
    except Exception as error:
        print(f"roblox-launcher: robux: {error}", file=sys.stderr)
    account["avatar_url"] = None
    try:
        account["avatar_url"] = fetch_headshot_urls([account["id"]]).get(account["id"])
    except Exception as error:
        print(f"roblox-launcher: avatar: {error}", file=sys.stderr)
    return account


def normalize_v1_game(item):
    if not isinstance(item, dict):
        return None
    universe_id = positive_int(item.get("id"))
    place_id = positive_int(item.get("rootPlaceId"))
    name = item.get("name")
    if (
        universe_id is None
        or place_id is None
        or not isinstance(name, str)
        or not name.strip()
    ):
        return None
    creator = None
    raw_creator = item.get("creator")
    if isinstance(raw_creator, dict) and isinstance(raw_creator.get("name"), str):
        creator = raw_creator["name"].strip() or None
    return {
        "place_id": place_id,
        "universe_id": universe_id,
        "name": name.strip(),
        "players": count(item.get("playing")),
        "creator": creator,
    }


def parse_v1_games(data):
    if not isinstance(data, dict) or not isinstance(data.get("data"), list):
        raise ValueError("unexpected game list from Roblox")
    games = []
    seen = set()
    for item in data["data"]:
        game = normalize_v1_game(item)
        if game is None or game["universe_id"] in seen:
            continue
        seen.add(game["universe_id"])
        games.append(game)
    return games


def fetch_games_by_universe_ids(universe_ids, cookie=None, limit=MAX_GAMES):
    unique = [uid for uid in dict.fromkeys(universe_ids) if uid]
    by_id = {}
    for start in range(0, len(unique), 50):
        chunk = unique[start : start + 50]
        params = urllib.parse.urlencode(
            {"universeIds": ",".join(str(uid) for uid in chunk)}
        )
        data = http_get_json(f"{GAME_DETAILS_URL}?{params}", cookie=cookie)
        for game in parse_v1_games(data):
            by_id.setdefault(game["universe_id"], game)
    ordered = []
    for universe_id in unique:
        game = by_id.get(universe_id)
        if game is None:
            continue
        ordered.append(game)
        if len(ordered) >= limit:
            break
    return ordered


def parse_favorites(data):
    if not isinstance(data, dict) or not isinstance(data.get("data"), list):
        raise ValueError("unexpected favorites from Roblox")
    games = []
    seen = set()
    for item in data["data"]:
        if not isinstance(item, dict):
            continue
        universe_id = positive_int(item.get("id"))
        root = item.get("rootPlace")
        place_id = positive_int(root.get("id")) if isinstance(root, dict) else None
        if place_id is None:
            place_id = positive_int(item.get("rootPlaceId"))
        name = item.get("name")
        if (
            universe_id is None
            or place_id is None
            or not isinstance(name, str)
            or not name.strip()
        ):
            continue
        if place_id in seen:
            continue
        seen.add(place_id)
        creator = None
        raw_creator = item.get("creator")
        if isinstance(raw_creator, dict) and isinstance(raw_creator.get("name"), str):
            creator = raw_creator["name"].strip() or None
        elif isinstance(item.get("creatorName"), str) and item["creatorName"].strip():
            creator = item["creatorName"].strip()
        games.append(
            {
                "place_id": place_id,
                "universe_id": universe_id,
                "name": name.strip(),
                "players": 0,
                "creator": creator,
            }
        )
    return games


def fetch_favorites(cookie, user_id):
    games = []
    seen = set()
    cursor = ""
    for _page in range(5):
        params = {"limit": 50}
        if cursor:
            params["cursor"] = cursor
        url = FAVORITES_URL.format(user_id=user_id)
        data = http_get_json(
            f"{url}?{urllib.parse.urlencode(params)}", cookie=cookie
        )
        for game in parse_favorites(data):
            if len(games) >= MAX_FAVORITES:
                break
            if game["place_id"] in seen:
                continue
            seen.add(game["place_id"])
            games.append(game)
        cursor = data.get("nextPageCursor") if isinstance(data, dict) else None
        if len(games) >= MAX_FAVORITES or not isinstance(cursor, str) or not cursor:
            break
    if games:
        try:
            counts = {
                game["universe_id"]: game["players"]
                for game in fetch_games_by_universe_ids(
                    [game["universe_id"] for game in games],
                    cookie=cookie,
                    limit=len(games),
                )
            }
            for game in games:
                game["players"] = counts.get(game["universe_id"], 0)
        except Exception as error:
            print(f"roblox-launcher: favorite player counts: {error}", file=sys.stderr)
    return games


def parse_home_universes(data, topic_id, topic_name=None):
    if not isinstance(data, dict) or not isinstance(data.get("sorts"), list):
        raise ValueError("unexpected Home list from Roblox")
    metadata = data.get("contentMetadata")
    game_metadata = metadata.get("Game") if isinstance(metadata, dict) else None
    universe_ids = []
    seen = set()
    for sort in data["sorts"]:
        if not isinstance(sort, dict):
            continue
        title = sort.get("topic")
        if positive_int(sort.get("topicId")) != topic_id and not (
            topic_name
            and isinstance(title, str)
            and title.strip().lower() == topic_name.lower()
        ):
            continue
        items = sort.get("recommendationList")
        if not isinstance(items, list):
            continue
        for item in items:
            if not isinstance(item, dict) or item.get("contentType") != "Game":
                continue
            universe_id = positive_int(item.get("contentId"))
            if universe_id is None or universe_id in seen:
                continue
            if isinstance(game_metadata, dict):
                meta = game_metadata.get(str(universe_id))
                if isinstance(meta, dict) and meta.get("isSponsored") is True:
                    continue
            seen.add(universe_id)
            universe_ids.append(universe_id)
    return universe_ids


def parse_continue_universes(data):
    return parse_home_universes(data, CONTINUE_TOPIC_ID, "Continue")


def parse_recommended_universes(data):
    return parse_home_universes(data, RECOMMENDED_TOPIC_ID, "Recommended for you")


def home_games_from_metadata(data, universe_ids):
    metadata = data.get("contentMetadata") if isinstance(data, dict) else None
    game_metadata = metadata.get("Game") if isinstance(metadata, dict) else None
    by_id = {}
    if not isinstance(game_metadata, dict):
        return by_id
    for universe_id in universe_ids:
        meta = game_metadata.get(str(universe_id))
        if not isinstance(meta, dict) or meta.get("isSponsored") is True:
            continue
        name = meta.get("name")
        place_id = positive_int(meta.get("rootPlaceId"))
        if place_id is None and isinstance(meta.get("rootPlace"), dict):
            place_id = positive_int(meta["rootPlace"].get("id"))
        if place_id is None or not isinstance(name, str) or not name.strip():
            continue
        creator = meta.get("creatorName")
        by_id[universe_id] = {
            "place_id": place_id,
            "universe_id": universe_id,
            "name": name.strip(),
            "players": count(meta.get("playerCount")),
            "creator": creator.strip()
            if isinstance(creator, str) and creator.strip()
            else None,
        }
    return by_id


def fetch_home_games(cookie, topic_id, topic_name):
    data = http_post_json(
        RECOMMENDATION_URL,
        {"pageType": "Home", "sessionId": new_session_uuid()},
        cookie=cookie,
    )
    universe_ids = parse_home_universes(data, topic_id, topic_name)[:MAX_HOME_GAMES]
    if not universe_ids:
        return []
    by_id = home_games_from_metadata(data, universe_ids)
    missing = [uid for uid in universe_ids if uid not in by_id]
    if missing:
        for game in fetch_games_by_universe_ids(
            missing, cookie=cookie, limit=len(missing)
        ):
            by_id.setdefault(game["universe_id"], game)
    return [by_id[uid] for uid in universe_ids if uid in by_id]


def fetch_continue_games(cookie):
    return fetch_home_games(cookie, CONTINUE_TOPIC_ID, "Continue")


def fetch_recommended_games(cookie):
    return fetch_home_games(cookie, RECOMMENDED_TOPIC_ID, "Recommended for you")


def parse_game_info(data):
    if (
        not isinstance(data, dict)
        or not isinstance(data.get("data"), list)
        or not data["data"]
    ):
        raise ValueError("game not found on Roblox")
    item = data["data"][0]
    game = normalize_v1_game(item)
    if game is None:
        raise ValueError("unexpected game details from Roblox")
    description = item.get("description")
    game["description"] = description if isinstance(description, str) else ""
    game["visits"] = count(item.get("visits"))
    game["max_players"] = count(item.get("maxPlayers"))
    game["favorited_count"] = count(item.get("favoritedCount"))
    game["is_favorited"] = item.get("isFavoritedByUser") is True
    genres = []
    for key in ("genre_l1", "genre_l2", "genre"):
        value = item.get(key)
        if not isinstance(value, str):
            continue
        value = value.strip()
        if value and value not in ("All", "N/A") and value not in genres:
            genres.append(value)
    game["genres"] = genres[:2]
    return game


def parse_votes(data):
    if (
        not isinstance(data, dict)
        or not isinstance(data.get("data"), list)
        or not data["data"]
    ):
        return 0, 0
    item = data["data"][0]
    if not isinstance(item, dict):
        return 0, 0
    return count(item.get("upVotes")), count(item.get("downVotes"))


def parse_media_image_ids(data):
    image_ids = []
    if not isinstance(data, dict) or not isinstance(data.get("data"), list):
        return image_ids
    for item in data["data"]:
        if not isinstance(item, dict) or item.get("approved") is False:
            continue
        if item.get("assetType") != "Image" and item.get("assetTypeId") != 1:
            continue
        image_id = positive_int(item.get("imageId"))
        if image_id is not None and image_id not in image_ids:
            image_ids.append(image_id)
    return image_ids


def fetch_asset_thumbnail_urls(asset_ids, size=SCREENSHOT_SIZE):
    result = {}
    unique = [aid for aid in dict.fromkeys(asset_ids) if aid]
    for start in range(0, len(unique), 50):
        chunk = unique[start : start + 50]
        params = urllib.parse.urlencode(
            {
                "assetIds": ",".join(str(asset_id) for asset_id in chunk),
                "size": size,
                "format": "Png",
                "isCircular": "false",
            }
        )
        try:
            data = http_get_json(f"{ASSET_THUMBNAILS_URL}?{params}")
        except Exception as error:
            print(f"roblox-launcher: asset thumbnails: {error}", file=sys.stderr)
            continue
        result.update(parse_completed_images(data))
    return result


def fetch_asset_thumbnails(asset_ids):
    if not asset_ids:
        return []
    images = fetch_asset_thumbnail_urls(asset_ids, SCREENSHOT_SIZE)
    return [images[asset_id] for asset_id in asset_ids if asset_id in images]


def parse_badges(data):
    if not isinstance(data, dict) or not isinstance(data.get("data"), list):
        raise ValueError("unexpected badges from Roblox")
    badges = []
    seen = set()
    for item in data["data"]:
        if not isinstance(item, dict) or item.get("enabled") is False:
            continue
        badge_id = positive_int(item.get("id"))
        name = item.get("displayName")
        if not isinstance(name, str) or not name.strip():
            name = item.get("name")
        if (
            badge_id is None
            or badge_id in seen
            or not isinstance(name, str)
            or not name.strip()
        ):
            continue
        seen.add(badge_id)
        icon_id = positive_int(item.get("displayIconImageId")) or positive_int(
            item.get("iconImageId")
        )
        statistics = item.get("statistics")
        awarded = (
            count(statistics.get("awardedCount"))
            if isinstance(statistics, dict)
            else 0
        )
        badges.append(
            {
                "id": badge_id,
                "name": name.strip(),
                "icon_id": icon_id,
                "icon_url": None,
                "awarded": awarded,
            }
        )
    return badges


def fetch_game_badges(universe_id, limit=MAX_BADGES):
    params = urllib.parse.urlencode({"limit": limit, "sortOrder": "Desc"})
    data = http_get_json(f"{BADGES_URL.format(universe_id=universe_id)}?{params}")
    badges = parse_badges(data)[:limit]
    icon_ids = [badge["icon_id"] for badge in badges if badge.get("icon_id")]
    if icon_ids:
        urls = fetch_asset_thumbnail_urls(icon_ids, BADGE_ICON_SIZE)
        for badge in badges:
            badge["icon_url"] = urls.get(badge.get("icon_id"))
    return badges


def parse_places(data):
    if not isinstance(data, dict) or not isinstance(data.get("data"), list):
        raise ValueError("unexpected place list from Roblox")
    places = []
    seen = set()
    for item in data["data"]:
        if not isinstance(item, dict):
            continue
        place_id = positive_int(item.get("id"))
        name = item.get("name")
        if (
            place_id is None
            or place_id in seen
            or not isinstance(name, str)
            or not name.strip()
        ):
            continue
        seen.add(place_id)
        places.append({"id": place_id, "name": name.strip()})
        if len(places) >= MAX_PLACES:
            break
    return places


def fetch_game_places(universe_id):
    params = urllib.parse.urlencode({"limit": 100, "sortOrder": "Asc"})
    data = http_get_json(
        f"{PLACES_URL.format(universe_id=universe_id)}?{params}", timeout=15
    )
    return parse_places(data)


def fetch_place_universe(place_id):
    data = http_get_json(
        PLACE_UNIVERSE_URL.format(place_id=place_id), timeout=15
    )
    if not isinstance(data, dict):
        raise ValueError("unexpected universe from Roblox")
    universe_id = positive_int(data.get("universeId"))
    if universe_id is None:
        raise ValueError("unexpected universe from Roblox")
    return universe_id


def fetch_recent_server_games(entries):
    result = {}
    universe_by_place = {}
    for entry in entries:
        if not isinstance(entry, dict):
            continue
        place_id = positive_int(entry.get("place_id"))
        if place_id is None:
            continue
        universe_id = positive_int(entry.get("universe_id"))
        if universe_id is not None:
            universe_by_place[place_id] = universe_id
    for entry in entries:
        if not isinstance(entry, dict):
            continue
        place_id = positive_int(entry.get("place_id"))
        if place_id is None or place_id in universe_by_place:
            continue
        try:
            universe_by_place[place_id] = fetch_place_universe(place_id)
        except Exception as error:
            print(f"roblox-launcher: recent universe: {error}", file=sys.stderr)
    by_universe = {}
    universe_ids = list(dict.fromkeys(universe_by_place.values()))
    if universe_ids:
        try:
            for game in fetch_games_by_universe_ids(
                universe_ids, limit=len(universe_ids)
            ):
                by_universe[game["universe_id"]] = game
        except Exception as error:
            print(f"roblox-launcher: recent games: {error}", file=sys.stderr)
    for entry in entries:
        if not isinstance(entry, dict):
            continue
        place_id = positive_int(entry.get("place_id"))
        if place_id is None:
            continue
        universe_id = (
            universe_by_place.get(place_id)
            or positive_int(entry.get("universe_id"))
        )
        game = by_universe.get(universe_id) or {}
        name = game.get("name") or _short_text(entry.get("name"))
        if not name:
            continue
        creator = game.get("creator") or _short_text(entry.get("creator"))
        info = {"name": name, "creator": creator}
        if universe_id is not None:
            info["universe_id"] = universe_id
        if isinstance(game.get("players"), int) and not isinstance(
            game.get("players"), bool
        ):
            info["players"] = game["players"]
        result[place_id] = info
    return result


def check_server_alive(cookie, place_id, job_id):
    place_id = positive_int(place_id)
    job_id = _server_id_text(job_id)
    if not cookie or place_id is None or job_id is None:
        return None
    headers = {
        "User-Agent": "Roblox/WinInet",
        "Origin": "https://roblox.com",
        "Referer": f"https://www.roblox.com/games/{place_id}/",
    }
    try:
        data = http_post_json(
            GAMEJOIN_URL,
            {
                "placeId": place_id,
                "gameId": job_id,
                "gameJoinAttemptId": new_session_uuid(),
                "isTeleport": False,
            },
            cookie=cookie,
            timeout=15,
            extra_headers=headers,
        )
    except HttpError as error:
        if error.status in (400, 404):
            return False
        return None
    except Exception as error:
        print(f"roblox-launcher: server check: {error}", file=sys.stderr)
        return None
    if not isinstance(data, dict):
        return None
    script = data.get("joinScript")
    if isinstance(script, dict) and script:
        return True
    status = data.get("status")
    message = data.get("message")
    if isinstance(status, int) and not isinstance(status, bool):
        if status in (2, 6, 22):
            return True
        if status == 5:
            return False
        if isinstance(message, str):
            low = message.lower()
            if any(
                part in low
                for part in (
                    "could not find",
                    "not found",
                    "no longer",
                    "closed",
                    "does not exist",
                    "invalid game",
                    "invalid instance",
                )
            ):
                return False
        return None
    if isinstance(message, str) and "find requested game instance" in message.lower():
        return False
    return None


def _chat_text(value):
    return value.strip() if isinstance(value, str) and value.strip() else ""


def _chat_first_text(item, *keys):
    if not isinstance(item, dict):
        return ""
    for key in keys:
        text = _chat_text(item.get(key))
        if text:
            return text
    return ""


def _chat_first_id(item, *keys):
    if not isinstance(item, dict):
        return None
    for key in keys:
        value = positive_int(item.get(key))
        if value is not None:
            return value
    return None


def _chat_remember_users(container, users):
    if not isinstance(container, dict):
        return
    raw = container.get("user_data")
    if raw is None:
        raw = container.get("userData")
    if not isinstance(raw, dict):
        return
    for key, value in raw.items():
        user_id = positive_int(key)
        if user_id is None or not isinstance(value, dict):
            continue
        name = _chat_first_text(value, "name", "username")
        display = _chat_first_text(
            value, "display_name", "displayName", "combined_name"
        )
        if not name and not display:
            continue
        entry = users.setdefault(user_id, {})
        if name and not entry.get("name"):
            entry["name"] = name
        if (display or name) and not entry.get("display_name"):
            entry["display_name"] = display or name


def _chat_is_moderated_value(value):
    if not isinstance(value, str):
        return False
    text = value.strip().lower()
    if not text:
        return False
    negatives = (
        "notmoderated",
        "not_moderated",
        "not-moderated",
        "unmoderated",
        "nonmoderated",
        "non-moderated",
    )
    if any(part in text for part in negatives):
        return False
    return "moderated" in text


def _chat_moderated(item):
    if not isinstance(item, dict):
        return False
    if item.get("moderated") is True or item.get("filtered") is True:
        return True
    for key in (
        "moderation_type",
        "moderationType",
        "resultType",
        "result_type",
        "status",
    ):
        if _chat_is_moderated_value(item.get(key)):
            return True
    return False


def _parse_chat_message(item, fallback_id=None):
    if not isinstance(item, dict):
        return None
    message_id = _chat_first_text(item, "id", "message_id", "messageId")
    if not message_id and fallback_id:
        message_id = str(fallback_id)
    raw_content = item.get("content")
    content = ""
    if isinstance(raw_content, str):
        content = raw_content
    elif isinstance(raw_content, dict):
        content = _chat_first_text(raw_content, "text", "content", "body")
    if not content:
        content = _chat_first_text(
            item,
            "content_to_display",
            "contentToDisplay",
            "text",
            "content_text",
            "message",
            "body",
        )
    if not message_id and not content and not isinstance(raw_content, str):
        return None
    sender_id = _chat_first_id(
        item,
        "sender_user_id",
        "senderUserId",
        "sender_target_id",
        "senderTargetId",
        "sender_id",
        "senderId",
        "user_id",
    )
    sent = _chat_first_text(item, "created_at", "createdAt", "sent")
    moderated = _chat_moderated(item)
    deleted = item.get("is_deleted") is True or item.get("isDeleted") is True
    return {
        "id": message_id,
        "sender_id": sender_id or 0,
        "content": content,
        "sent": sent,
        "moderated": moderated,
        "deleted": deleted,
    }


def _chat_list(data, *keys):
    if isinstance(data, list):
        return data
    if not isinstance(data, dict):
        return []
    for key in keys:
        value = data.get(key)
        if isinstance(value, list):
            return value
    inner = data.get("data")
    if isinstance(inner, list):
        return inner
    if isinstance(inner, dict):
        for key in keys:
            value = inner.get(key)
            if isinstance(value, list):
                return value
    return []


def _chat_cursor(data):
    if not isinstance(data, dict):
        return None
    for key in ("next_cursor", "nextCursor", "nextPageCursor", "next_page_cursor"):
        value = data.get(key)
        if isinstance(value, str) and value:
            return value
    inner = data.get("data")
    if isinstance(inner, dict):
        return _chat_cursor(inner)
    return None


def parse_conversations(data):
    users = {}
    _chat_remember_users(data, users)
    items = _chat_list(data, "conversations")
    conversations = []
    seen = set()
    for item in items:
        if not isinstance(item, dict):
            continue
        conversation_id = _chat_first_text(item, "id", "conversation_id", "conversationId")
        if not conversation_id or conversation_id in seen:
            continue
        seen.add(conversation_id)
        _chat_remember_users(item, users)
        participants = []
        raw_ids = None
        for key in ("participant_user_ids", "participantUserIds", "participant_ids"):
            if isinstance(item.get(key), list):
                raw_ids = item[key]
                break
        if raw_ids is not None:
            for value in raw_ids:
                user_id = positive_int(value)
                if user_id is not None and user_id not in participants:
                    participants.append(user_id)
        raw_participants = item.get("participants")
        if isinstance(raw_participants, list):
            for value in raw_participants:
                if isinstance(value, dict):
                    user_id = _chat_first_id(value, "id", "targetId", "target_id", "user_id")
                    if user_id is not None:
                        if user_id not in participants:
                            participants.append(user_id)
                        name = _chat_first_text(value, "name", "username")
                        display = _chat_first_text(value, "display_name", "displayName")
                        if name or display:
                            entry = users.setdefault(user_id, {})
                            if name and not entry.get("name"):
                                entry["name"] = name
                            if (display or name) and not entry.get("display_name"):
                                entry["display_name"] = display or name
                else:
                    user_id = positive_int(value)
                    if user_id is not None and user_id not in participants:
                        participants.append(user_id)
        created_by = _chat_first_id(item, "created_by", "createdBy", "initiator_id")
        if created_by is not None and created_by not in participants:
            participants.append(created_by)
        messages = []
        if isinstance(item.get("messages"), list):
            for value in item["messages"]:
                message = _parse_chat_message(value)
                if message is not None:
                    messages.append(message)
        messages.sort(key=lambda message: message["sent"])
        last_message = messages[-1] if messages else None
        if last_message is None:
            for key in ("last_message", "lastMessage", "latest_message"):
                if isinstance(item.get(key), dict):
                    last_message = _parse_chat_message(item[key])
                    if last_message is not None:
                        break
        name = _chat_first_text(item, "name", "title")
        if not name:
            raw_title = item.get("conversationTitle")
            if raw_title is None:
                raw_title = item.get("conversation_title")
            if isinstance(raw_title, dict):
                name = _chat_first_text(raw_title, "titleForViewer", "title_for_viewer")
        updated = _chat_first_text(
            item,
            "updated_at",
            "updatedAt",
            "last_updated",
            "lastUpdated",
            "created_at",
            "createdAt",
        )
        unread = count(
            item.get(
                "unread_message_count",
                item.get("unreadMessageCount", item.get("unread", 0)),
            )
        )
        conversation_type = _chat_first_text(
            item, "type", "conversation_type", "conversationType"
        )
        if conversation_type == "OneToOneConversation":
            conversation_type = "one_to_one"
        elif conversation_type == "MultiUserConversation":
            conversation_type = "group"
        conversations.append(
            {
                "id": conversation_id,
                "type": conversation_type,
                "name": name,
                "participants": participants,
                "users": dict(users),
                "last_message": last_message,
                "unread": unread,
                "updated": updated or (last_message["sent"] if last_message else ""),
            }
        )
    return conversations, _chat_cursor(data)


def fetch_conversations(cookie, cursor=None, page_size=CHAT_PAGE_SIZE):
    params = {"include_user_data": "true", "pageSize": page_size}
    if cursor:
        params["cursor"] = cursor
    url = f"{CHAT_API_URL}/get-user-conversations?{urllib.parse.urlencode(params)}"
    data = http_get_json(url, cookie=cookie)
    conversations, next_cursor = parse_conversations(data)
    missing = set()
    for conversation in conversations:
        for user_id in conversation["participants"]:
            if user_id and user_id not in conversation["users"]:
                missing.add(user_id)
    if missing:
        try:
            profiles = fetch_users_by_ids(sorted(missing))
        except Exception as error:
            print(f"roblox-launcher: chat users: {error}", file=sys.stderr)
            profiles = {}
        for user_id, profile in profiles.items():
            for conversation in conversations:
                conversation["users"].setdefault(
                    user_id,
                    {
                        "name": profile["name"],
                        "display_name": profile["display_name"],
                    },
                )
    return conversations, next_cursor


def fetch_chat_messages(cookie, conversation_id, cursor=None, page_size=50):
    params = {"conversation_id": str(conversation_id), "pageSize": page_size}
    if cursor:
        params["cursor"] = cursor
    url = f"{CHAT_API_URL}/get-conversation-messages?{urllib.parse.urlencode(params)}"
    data = http_get_json(url, cookie=cookie)
    messages = []
    seen = set()
    for item in _chat_list(data, "messages"):
        message = _parse_chat_message(item)
        if message is None:
            continue
        key = message["id"] or (message["sender_id"], message["sent"], message["content"])
        if key in seen:
            continue
        seen.add(key)
        messages.append(message)
    messages.sort(key=lambda message: message["sent"])
    return messages, _chat_cursor(data)


def send_chat_message(cookie, conversation_id, content):
    text = content.strip() if isinstance(content, str) else ""
    if not text:
        raise ValueError("message is empty")
    text = text[:MAX_MESSAGE_LENGTH]
    data = http_post_json(
        f"{CHAT_API_URL}/send-messages",
        {"conversation_id": str(conversation_id), "messages": [{"content": text}]},
        cookie=cookie,
    )
    response_moderated = _chat_moderated(data)
    for item in _chat_list(data, "messages"):
        message = _parse_chat_message(item)
        if message is not None:
            if response_moderated and not message.get("moderated"):
                message["moderated"] = True
            return message
    if response_moderated:
        return {
            "id": "",
            "sender_id": 0,
            "content": "",
            "sent": "",
            "moderated": True,
            "deleted": False,
        }
    return None


def start_one_to_one_conversation(cookie, user_id):
    data = http_post_json(
        f"{CHAT_API_URL}/create-conversations",
        {
            "conversations": [
                {"type": "one_to_one", "participant_user_ids": [int(user_id)]}
            ],
            "include_user_data": True,
        },
        cookie=cookie,
    )
    conversations, _cursor = parse_conversations(data)
    if conversations:
        return conversations[0]
    raise ValueError("unexpected conversation from Roblox")


def fetch_game_details(game, cookie=None):
    universe_id = game.get("universe_id")
    if universe_id is None:
        raise ValueError("missing universe id")
    params = urllib.parse.urlencode({"universeIds": universe_id})
    details = dict(game)
    details.update(
        parse_game_info(http_get_json(f"{GAME_DETAILS_URL}?{params}", cookie=cookie))
    )
    details["up_votes"] = 0
    details["down_votes"] = 0
    details["screenshots"] = []
    details["banner_url"] = None
    try:
        votes = http_get_json(
            f"{VOTES_URL}?{urllib.parse.urlencode({'universeIds': universe_id})}"
        )
        details["up_votes"], details["down_votes"] = parse_votes(votes)
    except Exception as error:
        print(f"roblox-launcher: votes: {error}", file=sys.stderr)
    try:
        media = http_get_json(GAME_MEDIA_URL.format(universe_id=universe_id))
        image_ids = parse_media_image_ids(media)[:6]
        details["screenshots"] = fetch_asset_thumbnails(image_ids)
    except Exception as error:
        print(f"roblox-launcher: screenshots: {error}", file=sys.stderr)
    try:
        urls = fetch_thumbnail_urls([universe_id], size=BANNER_SIZE)
        details["banner_url"] = urls.get(universe_id)
    except Exception as error:
        print(f"roblox-launcher: banner: {error}", file=sys.stderr)
    details["auth_expired"] = False
    if cookie:
        try:
            details["is_favorited"] = fetch_is_favorited(cookie, universe_id)
        except HttpError as error:
            if error.status == 401:
                details["auth_expired"] = True
            else:
                print(f"roblox-launcher: favorite state: {error}", file=sys.stderr)
        except Exception as error:
            print(f"roblox-launcher: favorite state: {error}", file=sys.stderr)
    return details


def fetch_is_favorited(cookie, universe_id):
    data = http_get_json(
        FAVORITE_STATE_URL.format(universe_id=universe_id), cookie=cookie
    )
    if not isinstance(data, dict):
        raise ValueError("unexpected favorite state from Roblox")
    return data.get("isFavorited") is True


def set_game_favorited(cookie, universe_id, is_favorited):
    http_post_json(
        FAVORITE_STATE_URL.format(universe_id=universe_id),
        {"isFavorited": bool(is_favorited)},
        cookie=cookie,
        allow_empty=True,
    )


def parse_servers(data):
    if not isinstance(data, dict) or not isinstance(data.get("data"), list):
        raise ValueError("unexpected server list from Roblox")
    servers = []
    seen = set()
    for item in data["data"]:
        if not isinstance(item, dict):
            continue
        server_id = item.get("id")
        if not isinstance(server_id, str) or not server_id.strip():
            continue
        server_id = server_id.strip()
        if server_id in seen:
            continue
        seen.add(server_id)
        ping = item.get("ping")
        if isinstance(ping, bool) or not isinstance(ping, (int, float)):
            ping = None
        else:
            ping = max(int(round(ping)), 0)
        fps = item.get("fps")
        if isinstance(fps, bool) or not isinstance(fps, (int, float)):
            fps = None
        else:
            fps = round(float(fps), 1)
        name = item.get("name")
        name = name.strip() if isinstance(name, str) and name.strip() else None
        owner = None
        raw_owner = item.get("owner")
        if isinstance(raw_owner, dict):
            for key in ("displayName", "display_name", "name", "username"):
                value = raw_owner.get(key)
                if isinstance(value, str) and value.strip():
                    owner = value.strip()
                    break
        elif isinstance(raw_owner, str) and raw_owner.strip():
            owner = raw_owner.strip()
        access_code = item.get("accessCode", item.get("access_code"))
        access_code = (
            access_code.strip()
            if isinstance(access_code, str) and access_code.strip()
            else None
        )
        version = item.get("version")
        if isinstance(version, bool) or not isinstance(version, int):
            version = positive_int(version)
        servers.append(
            {
                "id": server_id,
                "playing": count(item.get("playing")),
                "max_players": count(item.get("maxPlayers")),
                "ping": ping,
                "fps": fps,
                "name": name,
                "owner": owner,
                "access_code": access_code,
                "version": version,
            }
        )
    cursor = data.get("nextPageCursor")
    return servers, cursor if isinstance(cursor, str) and cursor else None


def fetch_game_servers(
    place_id, cursor=None, limit=SERVER_PAGE_LIMIT, include_full=False
):
    global _server_blocked_until
    params = {
        "sortOrder": "Desc",
        "limit": limit,
        "excludeFullGames": "false" if include_full else "true",
    }
    if cursor:
        params["cursor"] = cursor
    url = SERVERS_URL.format(place_id=place_id) + "?" + urllib.parse.urlencode(params)
    with _server_limit_lock:
        now = time.monotonic()
        wait = _server_limit_wait(now)
        if wait > 0:
            raise RateLimitError(wait)
        _server_call_times.append(now)
    try:
        return parse_servers(http_get_json(url))
    except HttpError as error:
        if error.status == 429:
            retry_after = error.retry_after or SERVER_WINDOW_SECONDS
            with _server_limit_lock:
                _server_blocked_until = max(
                    _server_blocked_until, time.monotonic() + retry_after
                )
            raise RateLimitError(retry_after) from None
        raise


def parse_server_locations(data):
    result = {}
    if not isinstance(data, dict) or not isinstance(data.get("servers"), list):
        return result
    for item in data["servers"]:
        if not isinstance(item, dict):
            continue
        server_id = item.get("server_id", item.get("id"))
        if not isinstance(server_id, str) or not server_id.strip():
            continue
        country = item.get("country")
        city = item.get("city")
        region = item.get("region")
        code = item.get("region_code")
        first_seen = item.get("first_seen")
        place_version = item.get("place_version")
        datacenter = item.get("datacenter_id")
        country = country.strip() if isinstance(country, str) and country.strip() else None
        city = city.strip() if isinstance(city, str) and city.strip() else None
        region = region.strip() if isinstance(region, str) and region.strip() else None
        code = code.strip().upper() if isinstance(code, str) and code.strip() else None
        if code is not None and len(code) != 2:
            code = None
        first_seen = (
            first_seen.strip()
            if isinstance(first_seen, str) and first_seen.strip()
            else None
        )
        if isinstance(place_version, bool) or not isinstance(place_version, int):
            place_version = positive_int(place_version)
        datacenter = (
            datacenter.strip()
            if isinstance(datacenter, str) and datacenter.strip()
            else None
        )
        if not (
            country
            or city
            or code
            or region
            or first_seen
            or place_version is not None
            or datacenter
        ):
            continue
        result[server_id.strip()] = {
            "country": country,
            "country_code": code,
            "city": city,
            "region": region,
            "first_seen": first_seen,
            "place_version": place_version,
            "datacenter_id": datacenter,
        }
    return result


def fetch_server_locations(place_id, server_ids):
    result = {}
    unique = [
        server_id
        for server_id in dict.fromkeys(server_ids or [])
        if isinstance(server_id, str) and server_id.strip()
    ]
    for start in range(0, len(unique), SERVER_LOCATION_CHUNK):
        chunk = unique[start : start + SERVER_LOCATION_CHUNK]
        params = urllib.parse.urlencode(
            {"place_id": place_id, "server_ids": ",".join(chunk)}
        )
        request = urllib.request.Request(
            f"{ROVALRA_SERVERS_URL}?{params}",
            headers={"User-Agent": USER_AGENT, "Accept": "application/json"},
        )
        try:
            with urllib.request.urlopen(request, timeout=15) as response:
                data = decode_json(response.read())
        except Exception as error:
            print(f"roblox-launcher: server locations: {error}", file=sys.stderr)
            continue
        result.update(parse_server_locations(data))
    return result


def fetch_private_servers(cookie, place_id, cursor=None, limit=SERVER_PAGE_LIMIT):
    params = {"sortOrder": "Desc", "limit": limit}
    if cursor:
        params["cursor"] = cursor
    url = (
        PRIVATE_SERVERS_URL.format(place_id=place_id)
        + "?"
        + urllib.parse.urlencode(params)
    )
    return parse_servers(http_get_json(url, cookie=cookie))


def friends_in_place(friends, place_id):
    result = []
    for friend in friends or []:
        if not isinstance(friend, dict):
            continue
        presence = friend.get("presence")
        if not isinstance(presence, dict) or presence.get("type") != 2:
            continue
        if place_id in (presence.get("place_id"), presence.get("root_place_id")):
            result.append(friend)
    return result


def parse_friend_ids(data):
    if not isinstance(data, dict):
        raise ValueError("unexpected friends list from Roblox")
    items = data.get("data")
    if items is None:
        items = data.get("PageItems")
    if not isinstance(items, list):
        raise ValueError("unexpected friends list from Roblox")
    ids = []
    for item in items:
        if not isinstance(item, dict):
            continue
        friend_id = positive_int(item.get("id"))
        if friend_id is not None and friend_id not in ids:
            ids.append(friend_id)
    return ids


def _fetch_friend_ids_find(cookie, user_id, limit=MAX_FRIENDS):
    ids = []
    cursor = ""
    for _page in range(10):
        params = {"limit": 100}
        if cursor:
            params["cursor"] = cursor
        url = (
            FRIENDS_FIND_URL.format(user_id=user_id)
            + "?"
            + urllib.parse.urlencode(params)
        )
        data = http_get_json(url, cookie=cookie)
        for friend_id in parse_friend_ids(data):
            if len(ids) >= limit:
                break
            if friend_id not in ids:
                ids.append(friend_id)
        if len(ids) >= limit or not isinstance(data, dict):
            break
        next_cursor = data.get("NextCursor") or data.get("nextPageCursor")
        if not isinstance(next_cursor, str) or not next_cursor or next_cursor == cursor:
            break
        cursor = next_cursor
    return ids


def _fetch_friend_ids_legacy(cookie, user_id, limit=MAX_FRIENDS):
    ids = []
    cursor = ""
    for _page in range(6):
        url = FRIENDS_URL.format(user_id=user_id)
        if cursor:
            url += "?" + urllib.parse.urlencode({"cursor": cursor})
        data = http_get_json(url, cookie=cookie)
        for friend_id in parse_friend_ids(data):
            if len(ids) >= limit:
                break
            if friend_id not in ids:
                ids.append(friend_id)
        if len(ids) >= limit or not isinstance(data, dict):
            break
        cursor = data.get("nextPageCursor")
        if not isinstance(cursor, str) or not cursor:
            break
    return ids


def fetch_friend_ids(cookie, user_id):
    ids = []
    find_error = None
    try:
        for friend_id in _fetch_friend_ids_find(cookie, user_id):
            if len(ids) >= MAX_FRIENDS:
                break
            if friend_id not in ids:
                ids.append(friend_id)
    except Exception as error:
        find_error = error
    legacy_error = None
    if len(ids) < MAX_FRIENDS:
        try:
            for friend_id in _fetch_friend_ids_legacy(cookie, user_id):
                if len(ids) >= MAX_FRIENDS:
                    break
                if friend_id not in ids:
                    ids.append(friend_id)
        except Exception as error:
            legacy_error = error
    if not ids and legacy_error is not None and find_error is not None:
        raise legacy_error
    if not ids and legacy_error is not None:
        raise legacy_error
    if not ids and find_error is not None:
        raise find_error
    return ids[:MAX_FRIENDS]


def parse_presence(data):
    result = {}
    if not isinstance(data, dict) or not isinstance(data.get("userPresences"), list):
        raise ValueError("unexpected presence from Roblox")
    for item in data["userPresences"]:
        if not isinstance(item, dict):
            continue
        user_id = positive_int(item.get("userId"))
        if user_id is None:
            continue
        presence_type = item.get("userPresenceType")
        if isinstance(presence_type, bool):
            presence_type = 0
        try:
            presence_type = int(presence_type)
        except (TypeError, ValueError):
            presence_type = 0
        location = item.get("lastLocation")
        game_id = item.get("gameId")
        last_online = item.get("lastOnline")
        result[user_id] = {
            "type": presence_type,
            "location": location if isinstance(location, str) else "",
            "place_id": positive_int(item.get("placeId")),
            "root_place_id": positive_int(item.get("rootPlaceId")),
            "game_id": game_id if isinstance(game_id, str) and game_id else None,
            "universe_id": positive_int(item.get("universeId")),
            "last_online": last_online.strip()
            if isinstance(last_online, str) and last_online.strip()
            else None,
        }
    return result


def fetch_presence(cookie, user_ids):
    result = {}
    unique = [uid for uid in dict.fromkeys(user_ids) if uid]
    for start in range(0, len(unique), 50):
        chunk = unique[start : start + 50]
        data = http_post_json(PRESENCE_URL, {"userIds": chunk}, cookie=cookie)
        result.update(parse_presence(data))
    return result


OFFLINE_PRESENCE = {
    "type": 0,
    "location": "",
    "place_id": None,
    "root_place_id": None,
    "game_id": None,
    "universe_id": None,
    "last_online": None,
}


def presence_rank(presence_type):
    if presence_type == 2:
        return 0
    if presence_type == 1:
        return 1
    if presence_type == 3:
        return 2
    return 3


def parse_profile_insights(data):
    result = {}
    if not isinstance(data, dict) or not isinstance(data.get("userInsights"), list):
        return result
    for item in data["userInsights"]:
        if not isinstance(item, dict):
            continue
        target = positive_int(item.get("targetUser"))
        insights = item.get("profileInsights")
        if target is None or not isinstance(insights, list):
            continue
        entry = {}
        for insight in insights:
            if not isinstance(insight, dict):
                continue
            case = insight.get("insightCase")
            if case == 4:
                age = insight.get("friendshipAgeInsight")
                if isinstance(age, dict):
                    stamp = age.get("friendsSinceDateTime")
                    if isinstance(stamp, dict):
                        seconds = stamp.get("seconds")
                        if isinstance(seconds, (int, float)) and not isinstance(
                            seconds, bool
                        ):
                            entry["friends_since"] = (
                                datetime.fromtimestamp(
                                    float(seconds), tz=timezone.utc
                                )
                                .isoformat()
                                .replace("+00:00", "Z")
                            )
            elif case == 1:
                mutual = insight.get("mutualFriendInsight")
                if isinstance(mutual, dict) and isinstance(
                    mutual.get("mutualFriends"), dict
                ):
                    entry["mutual_friends"] = len(mutual["mutualFriends"])
            elif case == 2:
                origin = insight.get("friendRequestOriginInsight")
                if isinstance(origin, dict):
                    value = origin.get("friendRequestOriginSource")
                    if isinstance(value, str) and value.strip():
                        entry["friend_origin"] = value.strip()
            elif case == 5:
                age = insight.get("userAgeVerifiedInsight")
                if isinstance(age, dict):
                    value = age.get("verifiedAgeBandLabel")
                    if isinstance(value, str) and value.strip():
                        entry["verified_age"] = value.strip()
        result[target] = entry
    return result


def fetch_profile_insights(cookie, user_ids):
    result = {}
    if not cookie:
        return result
    unique = [uid for uid in dict.fromkeys(user_ids) if uid]
    for start in range(0, len(unique), 50):
        chunk = unique[start : start + 50]
        try:
            data = http_post_json(
                PROFILE_INSIGHTS_URL,
                {
                    "userIds": [str(uid) for uid in chunk],
                    "rankingStrategy": "tc_info_boost",
                },
                cookie=cookie,
                timeout=15,
            )
        except Exception as error:
            print(f"roblox-launcher: profile insights: {error}", file=sys.stderr)
            continue
        result.update(parse_profile_insights(data))
    return result


def fetch_friends(cookie, user_id):
    friend_ids = fetch_friend_ids(cookie, user_id)
    if not friend_ids:
        return []
    profiles = fetch_users_by_ids(friend_ids)
    ordered = [friend_id for friend_id in friend_ids if friend_id in profiles]
    if not ordered:
        return []
    try:
        presence = fetch_presence(cookie, ordered)
    except Exception as error:
        print(f"roblox-launcher: friend presence: {error}", file=sys.stderr)
        presence = {}
    try:
        insights = fetch_profile_insights(cookie, ordered)
    except Exception as error:
        print(f"roblox-launcher: friend insights: {error}", file=sys.stderr)
        insights = {}
    friends = []
    for friend_id in ordered:
        profile = profiles[friend_id]
        info = insights.get(friend_id) or {}
        friends.append(
            {
                "id": friend_id,
                "name": profile["name"],
                "display_name": profile["display_name"],
                "presence": presence.get(friend_id, dict(OFFLINE_PRESENCE)),
                "friends_since": info.get("friends_since"),
                "mutual_friends": info.get("mutual_friends"),
            }
        )
    friends.sort(key=lambda friend: presence_rank(friend["presence"]["type"]))
    return friends


def _profile_count(url):
    try:
        data = http_get_json(url, timeout=15)
    except Exception as error:
        print(f"roblox-launcher: profile count: {error}", file=sys.stderr)
        return None
    value = data.get("count") if isinstance(data, dict) else None
    if isinstance(value, int) and not isinstance(value, bool) and value >= 0:
        return value
    return None


def fetch_avatar_urls(user_ids):
    result = {}
    unique = [uid for uid in dict.fromkeys(user_ids) if uid]
    for start in range(0, len(unique), 100):
        chunk = unique[start : start + 100]
        params = urllib.parse.urlencode(
            {
                "userIds": ",".join(str(uid) for uid in chunk),
                "size": PROFILE_AVATAR_SIZE,
                "format": "Png",
                "isCircular": "false",
            }
        )
        try:
            data = http_get_json(f"{USER_AVATAR_URL}?{params}")
        except Exception as error:
            print(f"roblox-launcher: avatar: {error}", file=sys.stderr)
            continue
        result.update(parse_completed_images(data))
    return result


def _profile_text(value):
    return value.strip() if isinstance(value, str) and value.strip() else ""


def fetch_wearing(user_id):
    data = http_get_json(
        USER_AVATAR_DETAIL_URL.format(user_id=user_id), timeout=15
    )
    items = []
    assets = data.get("assets") if isinstance(data, dict) else None
    if not isinstance(assets, list):
        return items
    for item in assets:
        if not isinstance(item, dict):
            continue
        name = _profile_text(item.get("name"))
        if not name:
            continue
        asset_type = item.get("assetType")
        type_name = ""
        if isinstance(asset_type, dict):
            type_name = _profile_text(asset_type.get("name"))
        items.append(
            {
                "id": positive_int(item.get("id")),
                "name": name,
                "type": type_name or "Item",
            }
        )
        if len(items) >= PROFILE_MAX_WEARING:
            break
    return items


def fetch_user_groups(user_id):
    data = http_get_json(
        USER_GROUPS_URL.format(user_id=user_id), timeout=15
    )
    groups = []
    rows = data.get("data") if isinstance(data, dict) else None
    if not isinstance(rows, list):
        return groups
    for item in rows:
        if not isinstance(item, dict):
            continue
        group = item.get("group")
        role = item.get("role")
        if not isinstance(group, dict):
            continue
        group_id = positive_int(group.get("id"))
        name = _profile_text(group.get("name"))
        if group_id is None or not name:
            continue
        role_name = "Member"
        if isinstance(role, dict):
            role_name = _profile_text(role.get("name")) or role_name
        member_count = group.get("memberCount")
        if isinstance(member_count, bool) or not isinstance(member_count, int):
            member_count = None
        groups.append(
            {
                "id": group_id,
                "name": name,
                "role": role_name,
                "members": member_count,
                "verified": group.get("hasVerifiedBadge") is True,
            }
        )
        if len(groups) >= PROFILE_MAX_GROUPS:
            break
    return groups


def fetch_profile_favorites(user_id, limit=PROFILE_MAX_FAVORITES):
    params = urllib.parse.urlencode({"limit": 10, "sortOrder": "Desc"})
    url = FAVORITES_URL.format(user_id=user_id) + "?" + params
    games = parse_favorites(http_get_json(url, timeout=15))
    return games[: max(1, int(limit))]


def parse_user_outfits(data):
    if not isinstance(data, dict) or not isinstance(data.get("data"), list):
        raise ValueError("unexpected outfit list from Roblox")
    outfits = []
    seen = set()
    for item in data["data"]:
        if not isinstance(item, dict):
            continue
        outfit_id = positive_int(item.get("id"))
        name = item.get("name")
        if (
            outfit_id is None
            or outfit_id in seen
            or not isinstance(name, str)
            or not name.strip()
        ):
            continue
        seen.add(outfit_id)
        outfits.append({"id": outfit_id, "name": name.strip()})
        if len(outfits) >= PROFILE_MAX_OUTFITS:
            break
    return outfits


def fetch_outfit_thumbnails(outfit_ids):
    result = {}
    unique = [uid for uid in dict.fromkeys(outfit_ids) if uid]
    for start in range(0, len(unique), 100):
        chunk = unique[start : start + 100]
        params = urllib.parse.urlencode(
            {
                "userOutfitIds": ",".join(str(uid) for uid in chunk),
                "size": "150x150",
                "format": "Png",
                "isCircular": "false",
            }
        )
        try:
            data = http_get_json(f"{OUTFIT_THUMBNAILS_URL}?{params}", timeout=15)
        except Exception as error:
            print(f"roblox-launcher: outfit thumbnails: {error}", file=sys.stderr)
            continue
        result.update(parse_completed_images(data))
    return result


def fetch_user_outfits(user_id, limit=PROFILE_MAX_OUTFITS):
    params = urllib.parse.urlencode({"limit": 10, "isEditable": "false"})
    url = USER_OUTFITS_URL.format(user_id=user_id) + "?" + params
    outfits = parse_user_outfits(http_get_json(url, timeout=15))
    outfits = outfits[: max(1, int(limit))]
    if outfits:
        urls = fetch_outfit_thumbnails([outfit["id"] for outfit in outfits])
        for outfit in outfits:
            outfit["thumbnail_url"] = urls.get(outfit["id"])
    return outfits


def fetch_profile(user_id, cookie=None):
    user_id = positive_int(user_id)
    if user_id is None:
        raise ValueError("invalid user id")
    data = http_get_json(USER_URL.format(user_id=user_id), timeout=15)
    if not isinstance(data, dict):
        raise ValueError("unexpected profile from Roblox")
    profile_id = positive_int(data.get("id"))
    name = _profile_text(data.get("name"))
    if profile_id is None or not name:
        raise ValueError("unexpected profile from Roblox")
    profile = {
        "id": profile_id,
        "name": name,
        "display_name": _profile_text(data.get("displayName")) or name,
        "created": _profile_text(data.get("created")),
        "verified": data.get("hasVerifiedBadge") is True,
        "banned": data.get("isBanned") is True,
        "premium": False,
        "admin": False,
        "friends": None,
        "followers": None,
        "following": None,
        "friends_since": None,
        "mutual_friends": None,
        "friend_origin": None,
        "verified_age": None,
        "presence": None,
        "avatar_url": None,
        "wearing": [],
        "outfits": [],
        "groups": [],
        "favorite_games": [],
    }
    try:
        details = http_post_json(
            PROFILE_PLATFORM_URL,
            {
                "profileId": str(user_id),
                "profileType": "User",
                "components": [
                    {"component": "About"},
                    {"component": "UserProfileHeader"},
                ],
            },
            timeout=15,
        )
    except Exception as error:
        print(f"roblox-launcher: profile header: {error}", file=sys.stderr)
        details = None
    components = (
        details.get("components") if isinstance(details, dict) else None
    )
    if isinstance(components, dict):
        header = components.get("UserProfileHeader")
        if isinstance(header, dict):
            counts = header.get("counts")
            if isinstance(counts, dict):
                for key, field in (
                    ("friendsCount", "friends"),
                    ("followersCount", "followers"),
                    ("followingsCount", "following"),
                ):
                    value = counts.get(key)
                    if (
                        isinstance(value, int)
                        and not isinstance(value, bool)
                        and value >= 0
                    ):
                        profile[field] = value
            if header.get("isVerified") is True:
                profile["verified"] = True
            profile["premium"] = header.get("isPremium") is True
            profile["admin"] = header.get("isRobloxAdmin") is True
            names = header.get("names")
            if isinstance(names, dict):
                display = _profile_text(names.get("displayName"))
                if display:
                    profile["display_name"] = display
        about = components.get("About")
        if isinstance(about, dict):
            joined = _profile_text(about.get("joinDateTime"))
            if joined:
                profile["created"] = joined
            description = _profile_text(about.get("description"))
            if description:
                profile["description"] = description
    if profile["friends"] is None:
        profile["friends"] = _profile_count(
            FRIEND_COUNT_URL.format(user_id=user_id)
        )
    if profile["followers"] is None:
        profile["followers"] = _profile_count(
            FOLLOWER_COUNT_URL.format(user_id=user_id)
        )
    if profile["following"] is None:
        profile["following"] = _profile_count(
            FOLLOWING_COUNT_URL.format(user_id=user_id)
        )
    try:
        profile["avatar_url"] = fetch_avatar_urls([user_id]).get(user_id)
    except Exception as error:
        print(f"roblox-launcher: avatar: {error}", file=sys.stderr)
    if cookie:
        try:
            profile["presence"] = fetch_presence(cookie, [user_id]).get(user_id)
        except Exception as error:
            print(f"roblox-launcher: profile presence: {error}", file=sys.stderr)
        info = fetch_profile_insights(cookie, [user_id]).get(user_id) or {}
        for key in (
            "friends_since",
            "mutual_friends",
            "friend_origin",
            "verified_age",
        ):
            if info.get(key) is not None:
                profile[key] = info[key]
    for key, loader in (
        ("wearing", lambda: fetch_wearing(user_id)),
        ("outfits", lambda: fetch_user_outfits(user_id)),
        ("groups", lambda: fetch_user_groups(user_id)),
        ("favorite_games", lambda: fetch_profile_favorites(user_id)),
    ):
        try:
            profile[key] = loader()
        except Exception as error:
            print(f"roblox-launcher: profile {key}: {error}", file=sys.stderr)
    return profile


def thumbnail_path(url):
    digest = hashlib.sha256(url.encode()).hexdigest()[:24]
    return os.path.join(THUMBNAIL_CACHE, digest + ".png")


def download_thumbnail(url):
    path = thumbnail_path(url)
    try:
        with open(path, "rb") as cached:
            if cached.read(1):
                return path
    except OSError:
        pass
    request = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(request, timeout=20) as response:
        data = response.read()
    if not data:
        raise ValueError("empty image")
    directory = os.path.dirname(path)
    os.makedirs(directory, exist_ok=True)
    descriptor, temporary = tempfile.mkstemp(dir=directory, suffix=".tmp")
    try:
        with os.fdopen(descriptor, "wb") as handle:
            handle.write(data)
        os.replace(temporary, path)
    except BaseException:
        try:
            os.unlink(temporary)
        except OSError:
            pass
        raise
    return path
