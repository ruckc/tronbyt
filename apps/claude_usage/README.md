# Claude Usage (Tidbyt / Tronbyt app)

Shows your Claude Pro/Max **plan limits**, the same numbers `/usage` shows in Claude Code:

- **5h:** the current 5-hour session (hidden when no session is active)
- **7d:** the weekly limit

Each row shows:

- a bar of utilization, with a **white tick** where you would be if you used the window evenly from start to
  reset (the pace line)
- the percentage used
- the time until the window resets
- **pace:** percentage points ahead (`+24`, over-consuming) or behind (`-14`) the pace line

Colors follow pace: **green** at or under pace (up to +5), **yellow** +5 to +15, **red** more than +15 over or 95%+
used. Thresholds are `PACE_WARN` and `PACE_BAD` in `claude_usage.star`. Early in a window small amounts of use show as
large pace numbers, since little of the window has elapsed.

## How it works

1. You paste a Claude Code OAuth **refresh token** into the app's settings in tronbyt.
2. On render, the app exchanges it at `https://api.anthropic.com/v1/oauth/token` (Claude Code's public client id)
   for an access token, then calls `GET https://api.anthropic.com/api/oauth/usage`. Usage is cached for 2 minutes
   and the access token until 5 minutes before it expires.
3. **Refresh tokens are single-use.** Each refresh returns a new one, which the app stores in the pixlet cache under a
   key derived from a hash of the configured token. The tronbyt chart backs that cache with Valkey (`redis.enabled`,
   `REDIS_URL`) on a PVC, so the rotated token survives server restarts.

Caveats:

- `/api/oauth/usage` is undocumented and may change.
- A long-lived `claude setup-token` token does **not** work: it lacks the `user:profile` scope, and the usage
  endpoint returns 403.
- If the display shows **"Login expired"**, the stored token chain broke (for example the cache was wiped). Paste a
  fresh refresh token.

## Getting a refresh token

Use a **separate** login so the app's token chain doesn't fight with your everyday Claude Code session. Refreshing
spends the token, so sharing one would log one side out.

```sh
export CLAUDE_CONFIG_DIR="$(mktemp -d)"
claude auth login                      # browser sign-in with your Claude subscription account
jq -r .claudeAiOauth.refreshToken "$CLAUDE_CONFIG_DIR/.credentials.json"
```

On macOS, Claude Code may store the credentials in the Keychain instead of the file. Look for a
`Claude Code-credentials*` entry in Keychain Access, or run
`security find-generic-password -s "Claude Code-credentials" -w` (the service name may have a suffix for a custom
config dir).

Paste the `sk-ant-ort01-...` value into the app's **Refresh token** field in tronbyt, then delete the temp dir.
Don't run Claude Code with that config dir again: its own refresh would spend the token the app relies on.

## Local development

```sh
mise run app:check      # pixlet check
mise run app:preview    # render demo data to apps/claude_usage/preview.gif
mise run app:serve      # live preview at http://localhost:8080 (add ?demo=true, and &demo_no_5h=true to hide 5h)
```
