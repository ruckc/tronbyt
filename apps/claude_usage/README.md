# Claude Usage (Tidbyt / Tronbyt app)

Shows your Claude Pro/Max **plan limits**, the same numbers `/usage` shows in Claude Code:

- **5h:** current 5-hour session utilization, and time until it resets
- **7d:** weekly utilization, and time until it resets

Bars are green below 70%, yellow below 90% and red from 90%.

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
mise run app:serve      # live preview at http://localhost:8080 (demo data via ?demo=true)
```
