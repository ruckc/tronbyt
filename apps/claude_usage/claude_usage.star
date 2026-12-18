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

CLAUDE_ORANGE = "#D97757"
DIM = "#777777"
FONT = "tom-thumb"

# Rotated refresh tokens are kept far longer than any render interval; Redis
# persists them across restarts.
REFRESH_TTL = 60 * 60 * 24 * 90
USAGE_TTL = 120

def demo_usage():
    def window(p, d):
        return {"utilization": p, "resets_at": (time.now() + time.parse_duration(d)).format("2006-01-02T15:04:05Z07:00")}

    return {"five_hour": window(42.0, "2h13m30s"), "seven_day": window(78.0, "76h30m")}

def main(config):
    # demo=true renders sample data (used for previews and local testing).
    if config.bool("demo", False):
        return render_usage(demo_usage())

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

def pct(window):
    if window == None or window.get("utilization") == None:
        return None
    return float(window["utilization"])

def bar_color(p):
    if p >= 90:
        return "#FF3B30"
    if p >= 70:
        return "#FFCC00"
    return "#34C759"

def until(window):
    if window == None or not window.get("resets_at"):
        return ""
    d = time.parse_time(window["resets_at"]) - time.now()
    mins = int(d.minutes)
    if mins <= 0:
        return "now"
    if mins < 60:
        return "%dm" % mins
    hours = mins // 60
    if hours < 24:
        m = mins % 60
        return "%dh%s%dm" % (hours, "0" if m < 10 else "", m)
    return "%dd%dh" % (hours // 24, hours % 24)

def usage_row(label, window):
    p = pct(window)
    if p == None:
        return render.Row(children = [
            render.Text(label, font = FONT, color = DIM),
            render.Text(" n/a", font = FONT, color = DIM),
        ])
    p = min(100.0, max(0.0, p))
    width = 30
    filled = int(math.round(width * p / 100.0))
    return render.Column(children = [
        render.Row(
            cross_align = "center",
            children = [
                render.Box(width = 9, height = 6, child = render.Text(label, font = FONT, color = "#FFFFFF")),
                render.Stack(children = [
                    render.Box(width = width, height = 4, color = "#262626"),
                    render.Box(width = max(filled, 1) if p > 0 else 1, height = 4, color = bar_color(p) if p > 0 else "#262626"),
                ]),
                render.Box(width = 1, height = 6),
                render.Text("%d%%" % int(math.round(p)), font = FONT, color = bar_color(p)),
            ],
        ),
        render.Row(children = [
            render.Box(width = 9, height = 6),
            render.Text("rst " + until(window), font = FONT, color = DIM),
        ]),
    ])

def render_usage(usage):
    return render.Root(
        max_age = 60,
        child = render.Padding(
            pad = (1, 0, 0, 0),
            child = render.Column(
                children = [
                    render.Text("Claude", font = FONT, color = CLAUDE_ORANGE),
                    usage_row("5h", usage.get("five_hour")),
                    usage_row("7d", usage.get("seven_day")),
                ],
            ),
        ),
    )

def message(l1, l2, l3):
    return render.Root(
        child = render.Padding(
            pad = (1, 0, 0, 0),
            child = render.Column(children = [
                render.Text("Claude", font = FONT, color = CLAUDE_ORANGE),
                render.Text(l1, font = FONT),
                render.Text(l2, font = FONT),
                render.Text(l3, font = FONT, color = DIM),
            ]),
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
