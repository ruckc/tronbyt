"""
Applet: Claude Usage
Summary: Claude plan usage limits
Description: Shows Claude Pro/Max subscription usage (5-hour session and
  weekly limits) and the time until each window resets, the same numbers as
  /usage in Claude Code.
Author: ruckc

Auth: a Claude Code OAuth *refresh token* from a dedicated login (see
README.md). Refresh tokens are single-use: every refresh returns a new one,
which this app keeps in the pixlet cache keyed by a hash of the configured
token. Run tronbyt with a persistent cache (REDIS_URL) or a server restart
loses the rotated token and you must paste a fresh one.

Uses the undocumented https://api.anthropic.com/api/oauth/usage endpoint,
which may change without notice.
"""

load("cache.star", "cache")
load("encoding/json.star", "json")
load("hash.star", "hash")
load("http.star", "http")
load("math.star", "math")
load("render.star", "render")
load("schema.star", "schema")
load("time.star", "time")

TOKEN_URL = "https://api.anthropic.com/v1/oauth/token"
USAGE_URL = "https://api.anthropic.com/api/oauth/usage"
CLIENT_ID = "9d1c250a-e61b-44d9-88ed-5944d1962f5e"  # Claude Code OAuth client

DIM = "#777777"
FONT = "tom-thumb"

# Rotated refresh tokens are kept far longer than any render interval; Redis
# persists them across restarts.
REFRESH_TTL = 60 * 60 * 24 * 90
USAGE_TTL = 120

def demo_usage():
    def window(p, d):
        return {"utilization": p, "resets_at": (time.now() + time.parse_duration(d)).format("2006-01-02T15:04:05Z07:00")}

    # 5h: 42% used, 56% of the window gone (under pace).
    # 7d: 78% used, 54% of the window gone (over pace).
    return {"five_hour": window(42.0, "2h13m30s"), "seven_day": window(78.0, "76h30m")}

def main(config):
    # demo=true renders sample data (used for previews and local testing).
    if config.bool("demo", False):
        usage = demo_usage()
        if config.bool("demo_no_5h", False):
            usage["five_hour"] = None
        return render_usage(usage)

    configured = (config.str("refresh_token", "") or "").strip()
    if not configured:
        return message("Add refresh", "token in", "app settings")

    key = "claude_usage:" + hash.sha256(configured)[:16]

    usage = cached_json(key + ":usage")
    if usage == None:
        token = access_token(key, configured)
        if type(token) == "dict":  # error
            return message(token["l1"], token["l2"], token["l3"])

        resp = http.get(USAGE_URL, headers = {
            "Authorization": "Bearer " + token,
            "anthropic-beta": "oauth-2025-04-20",
            "Accept": "application/json",
        })
        if resp.status_code == 401:
            cache.set(key + ":access", "", ttl_seconds = 1)
            return message("Auth expired", "retrying", "next render")
        if resp.status_code != 200:
            print("usage request failed: %d %s" % (resp.status_code, resp.body()))
            return message("Usage API", "error", str(resp.status_code))
        usage = resp.json()
        cache.set(key + ":usage", json.encode(usage), ttl_seconds = USAGE_TTL)

    return render_usage(usage)

def cached_json(k):
    v = cache.get(k)
    if v == None or v == "":
        return None
    return json.decode(v)

def access_token(key, configured):
    """Returns a valid access token string, or an error dict for display."""
    tok = cache.get(key + ":access")
    if tok:
        return tok

    refresh = cache.get(key + ":refresh") or configured
    resp = http.post(TOKEN_URL, headers = {"Content-Type": "application/json"}, json_body = {
        "grant_type": "refresh_token",
        "refresh_token": refresh,
        "client_id": CLIENT_ID,
    })
    if resp.status_code != 200:
        print("token refresh failed: %d %s" % (resp.status_code, resp.body()))
        if resp.status_code in (400, 401):
            return {"l1": "Login expired", "l2": "paste a new", "l3": "refresh token"}
        return {"l1": "Token refresh", "l2": "error", "l3": str(resp.status_code)}

    body = resp.json()

    # Store the rotated refresh token first: the old one is already spent.
    if body.get("refresh_token"):
        cache.set(key + ":refresh", body["refresh_token"], ttl_seconds = REFRESH_TTL)
    expires_in = int(body.get("expires_in", 3600))
    cache.set(key + ":access", body["access_token"], ttl_seconds = max(60, expires_in - 300))
    return body["access_token"]

# Window lengths, used to work out how much of each window has elapsed.
WINDOWS = [
    ("5h", "five_hour", 5 * 3600),
    ("7d", "seven_day", 7 * 24 * 3600),
]

# How far over the even-pace line (in percentage points) counts as "a bit"
# over (yellow) vs "well" over (red).
PACE_WARN = 5
PACE_BAD = 15

GREEN = "#34C759"
YELLOW = "#FFCC00"
RED = "#FF3B30"
BAR_BG = "#262626"
BAR_WIDTH = 35

def window_stats(window, length_s):
    """Returns {pct, expected, left_s} or None when the window isn't active.

    expected is the utilization you'd be at by now if you used the window
    evenly from start to reset (the "pace" line).
    """
    if window == None or window.get("utilization") == None or not window.get("resets_at"):
        return None
    p = min(100.0, max(0.0, float(window["utilization"])))
    left_s = (time.parse_time(window["resets_at"]) - time.now()).seconds
    left_s = min(float(length_s), max(0.0, left_s))
    expected = 100.0 * (length_s - left_s) / length_s
    return {"pct": p, "expected": expected, "left_s": left_s}

def pace_color(s):
    over = s["pct"] - s["expected"]
    if s["pct"] >= 95 or over > PACE_BAD:
        return RED
    if over > PACE_WARN:
        return YELLOW
    return GREEN

def fmt_left(left_s):
    mins = int(left_s // 60)
    if mins <= 0:
        return "now"
    if mins < 60:
        return "%dm" % mins
    hours = mins // 60
    if hours < 24:
        m = mins % 60
        return "%dh%s%dm" % (hours, "0" if m < 10 else "", m)
    return "%dd%dh" % (hours // 24, hours % 24)

def fmt_pace(s):
    """Signed points vs the even-pace line: +12 = 12 points ahead of pace (over-consuming)."""
    over = int(math.round(s["pct"] - s["expected"]))
    if over > 0:
        return "+%d" % over
    return "%d" % over

def bar(s, color):
    filled = int(math.round(BAR_WIDTH * s["pct"] / 100.0))
    tick = min(BAR_WIDTH - 1, int(math.round(BAR_WIDTH * s["expected"] / 100.0)))
    layers = [render.Padding(pad = (0, 1, 0, 0), child = render.Box(width = BAR_WIDTH, height = 4, color = BAR_BG))]
    if filled > 0:
        layers.append(render.Padding(pad = (0, 1, 0, 0), child = render.Box(width = filled, height = 4, color = color)))

    # White tick = where usage would be on an even pace.
    layers.append(render.Padding(pad = (tick, 0, 0, 0), child = render.Box(width = 1, height = 6, color = "#FFFFFF")))
    return render.Stack(children = layers)

def usage_block(label, s):
    color = pace_color(s)
    return render.Column(children = [
        render.Row(
            cross_align = "center",
            children = [
                render.Box(width = 9, height = 6, child = render.Text(label, font = FONT, color = "#FFFFFF")),
                bar(s, color),
                render.Box(width = 2, height = 6),
                render.Text("%d%%" % int(math.round(s["pct"])), font = FONT, color = color),
            ],
        ),
        render.Row(children = [
            render.Box(width = 9, height = 6),
            render.Box(width = BAR_WIDTH + 2, height = 6, child = render.Row(
                expanded = True,
                main_align = "space_between",
                children = [
                    render.Text(fmt_left(s["left_s"]), font = FONT, color = DIM),
                    render.Text(fmt_pace(s), font = FONT, color = color),
                ],
            )),
        ]),
    ])

def render_usage(usage):
    blocks = []
    for label, field, length_s in WINDOWS:
        s = window_stats(usage.get(field), length_s)
        if s != None:
            blocks.append(usage_block(label, s))

    if not blocks:
        return message("No usage", "data yet", "")

    return render.Root(
        max_age = 60,
        child = render.Box(
            padding = 1,
            child = render.Column(
                expanded = True,
                main_align = "space_evenly",
                children = blocks,
            ),
        ),
    )

def message(l1, l2, l3):
    return render.Root(
        child = render.Box(
            padding = 1,
            child = render.Column(
                expanded = True,
                main_align = "center",
                children = [
                    render.Text(l1, font = FONT),
                    render.Text(l2, font = FONT),
                    render.Text(l3, font = FONT, color = DIM),
                ],
            ),
        ),
    )

def get_schema():
    return schema.Schema(
        version = "1",
        fields = [
            schema.Text(
                id = "refresh_token",
                name = "Refresh token",
                desc = "Claude Code OAuth refresh token (sk-ant-ort01-...) from a dedicated login. See the app README.",
                icon = "key",
            ),
        ],
    )
