# tronbyt

Helm deployment of [Tronbyt server](https://github.com/tronbyt/server), a self-hosted Tidbyt backend. It runs in the enzarb `env-tronbyt` namespace at **https://tronbyt.ruck.io**.

## Layout

| Path | Purpose |
| --- | --- |
| `charts/tronbyt/` | Helm chart: Deployment, Service, PVC (SQLite + apps cache), enzarb `Exposure` |
| `values/env-tronbyt.yaml` | Overrides for this environment |
| `mise.toml` | Pinned helm/kubectl CLIs and the deploy/ops tasks |

## Deploy

Tools come from [mise](https://mise.jdx.dev): `mise install` installs the pinned helm and kubectl.

```sh
mise tasks                               # list tasks
mise run lint                            # helm lint
mise run diff                            # server-side dry run of an upgrade
mise run deploy                          # install / upgrade in env-tronbyt
mise run deploy --set image.tag=2.7.1    # bump the server version
mise run status                          # release, pod, exposure/DNS state
mise run logs                            # follow server logs
mise run restart                         # restart the pod (e.g. after egress changes)
```

## Notes

- **Ingress:** the `Exposure` CR publishes the service at `https://<id>.enzarb.dev` and terminates TLS. The custom
  host needs a DNS-only (not proxied) CNAME `tronbyt.ruck.io -> <id>.enzarb.dev`. Check the target with
  `kubectl --context tronbyt get exposure tronbyt -o jsonpath='{.status.hosts}'`.
- **Egress:** the server clones `github.com/tronbyt/apps` and fetches firmware from `api.github.com` (plus
  `objects.githubusercontent.com` / `release-assets.githubusercontent.com` for the downloads). The environment's
  network policy must allow those hosts.
- **Storage:** SQLite in the `tronbyt-data` PVC (kept on `helm uninstall`). One replica with the `Recreate` strategy.
- **Users:** `ENABLE_USER_REGISTRATION=false`. The first account can still register, and every later account is
  created by the admin.
- `enableServiceLinks: false` is required: otherwise Kubernetes injects `TRONBYT_PORT=tcp://...` from the Service,
  and the server tries to listen on that value.

## Connecting a Tidbyt

1. Sign up at https://tronbyt.ruck.io. The first user becomes admin.
2. Add a device, then download the firmware it generates for that device (the firmware has the server URL and WiFi
   details built in).
3. Flash it to the Tidbyt over USB with the web flasher or `esptool`. See the tronbyt/firmware-esp32 docs.
