# zTripwire

![Elixir](https://img.shields.io/badge/Elixir-1.19-4B275F?logo=elixir&logoColor=white)
![Phoenix](https://img.shields.io/badge/Phoenix-1.8-FD4F00?logo=phoenixframework&logoColor=white)
![LiveView](https://img.shields.io/badge/LiveView-1.2-FD4F00?logo=phoenixframework&logoColor=white)
![Ecto SQLite](https://img.shields.io/badge/Ecto-SQLite-003B57?logo=sqlite&logoColor=white)
![Bandit](https://img.shields.io/badge/Bandit-1.15-1F2D3D)
![EVE SSO](https://img.shields.io/badge/EVE%20Online-SSO-2E5C8A)
[![CI](https://github.com/sudo-adduser-jordan/ztripwire/actions/workflows/ci.yml/badge.svg)](https://github.com/sudo-adduser-jordan/ztripwire/actions/workflows/ci.yml)

Wormhole chain mapping for EVE Online: maps, signatures, notes and live character tracking over ESI.

![zTripwire demo](assets/demo.gif)

## Quick start

```sh
task start
```

## Deploy

### Local

```sh
task setup
export EVESSO_CLIENT_ID=
export EVESSO_CLIENT_SECRET=
export EVESSO_CALLBACK_URL=https://tripwire.example.com/auth/evesso/callback
task start
```

### Docker

```sh
task docker:start
```
## Variables

| Variable | Purpose |
|---|---|
| `EVESSO_CLIENT_ID` | EVE application client id; required for SSO (demo mode works without it) |
| `EVESSO_CLIENT_SECRET` | EVE application secret (alias `EVESSO_SECRET_KEY`) |
| `EVESSO_CALLBACK_URL` | Overrides the request-derived callback URL; the registered dev URI is `http://localhost:4000/auth/evesso/callback`; set the public HTTPS URL behind a proxy |
| `COMMIT_HASH` | Deployment commit SHA recorded in every log event (`env.commit_hash`); Docker builds set it via `--build-arg COMMIT_HASH=$(git rev-parse HEAD)` (alias `GITHUB_SHA`) |

## Logging

One wide event per request per service via `Ztripwire.Log` (`info`/`error` only, JSONL in `logs/`).

Canonical fields: `event`, `request_id`, `outcome` (`success`/`client_error`/`error`), `duration_ms`, `status_code`, `eve_id`, `source`, plus `env` (`environment`, `version`, `commit_hash`).

HTTP requests use `ZtripwireWeb.Plugs.WideEvent`; handlers add business context with `WideEvent.put/2` instead of extra log lines. ESI hops emit `esi_request`/`esi_cache_hit`; failures set `outcome: "error"` and share `request_id`.

## Tasks

```sh
task install     # deps.get, assets.setup, npm ci
task update      # deps.update --all, npm update
task remove      # rm -rf _build deps assets/node_modules priv/static/assets cover
task secrets     # generate dev/prod keys under priv/secrets/<env>
task setup       # install, secrets, log dirs, SDE download, wormhole data, ecto.setup, sync_sde, assets.build
task migrate     # dev + test migrations, secrets, backfill, sync_sde
task dev         # stop, secrets, SDE refresh, dev migrate, sync_sde, mix phx.server on port 4000
task start       # stop, SDE refresh, prod migrate/backfill/sync, assets, digest, detached prod server
task stop        # stop every server bound to this directory
task test        # mix test
task test:parallel PARTITIONS=4  # parallel OS-process partitions
task diagram     # assets/demo.gif, assets/schema.svg, assets/architecture.svg
task audit       # mix hex.audit + mix sobelow --skip
```

`task diagram` needs ffmpeg and Playwright's Chromium (`npx playwright install chromium` in `assets/`); it boots a temporary dev server, so it also needs a migrated dev database.

```sh
task migrate:prod   # production migrations, backfill, sync_sde
task docker:install # build ztripwire:local
task docker         # build and serve in the background (same as docker:start)
task docker:start
task docker:stop
task docker:remove
```

![Database schema](assets/schema.svg)

![Architecture](assets/architecture.svg)
