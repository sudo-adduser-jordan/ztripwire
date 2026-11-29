# zTripwire

![Elixir](https://img.shields.io/badge/Elixir-1.19-4B275F?logo=elixir&logoColor=white)
![Phoenix](https://img.shields.io/badge/Phoenix-1.8-FD4F00?logo=phoenixframework&logoColor=white)
![LiveView](https://img.shields.io/badge/LiveView-1.1-FD4F00?logo=phoenixframework&logoColor=white)
![Ecto SQLite](https://img.shields.io/badge/Ecto-SQLite-003B57?logo=sqlite&logoColor=white)
![Bandit](https://img.shields.io/badge/Bandit-1.15-1F2D3D)
![EVE SSO](https://img.shields.io/badge/EVE%20Online-SSO-2E5C8A)

Wormhole chain mapping for EVE Online: maps, signatures, notes and live character tracking over ESI.

## Quick start

Elixir ~> 1.19, Node.js/npm, curl and [Task](https://taskfile.dev) are required. Without the EVE SSO variables the app stays in demo mode.

```sh
cp .env.example .env
chmod 600 .env
$EDITOR .env
```

```sh
task setup
task dev
```

```sh
mix test
```

## Variables

| Variable | Purpose |
|---|---|
| `DATABASE_PATH` | SQLite file (prod; Docker `/data/ztripwire-prod.db`) |
| `PHX_SECRET_KEY_BASE` | cookie signing (`mix phx.gen.secret`) |
| `ZTRIPWIRE_CLOAK_KEY` | vault key for refresh tokens (`openssl rand -base64 32`) |
| `PHX_HOST` | public host for generated URLs |
| `EVESSO_CLIENT_ID` | EVE application client id |
| `EVESSO_CLIENT_SECRET` | EVE application secret (alias `EVESSO_SECRET_KEY`) |
| `EVESSO_CALLBACK_URL` | `http://localhost:4000/auth/evesso/callback` |
| `PORT` | HTTP port (default `4000`) |
| `ZTRIPWIRE_ADMIN_CHARACTER_IDS` | comma-separated EVE character ids promoted to admin |
| `ZTRIPWIRE_ADMIN_CORPORATION_IDS` | comma-separated EVE corporation ids promoted to admin |
| `ZTRIPWIRE_API_MASKS` | comma-separated mask ids the read-only `/api` may serve |
| `TRIPWIRE_API` | token for `/api`; unset answers 403 |
| `ZTRIPWIRE_USER_AGENT` | ESI user agent with a real contact |
| `ZTRIPWIRE_ESI_COMPATIBILITY_DATE` | `X-Compatibility-Date` (default `2026-05-18`) |
| `ZTRIPWIRE_CSP_CONNECT_SRC` | extra CSP `connect-src` origins |
| `ZTRIPWIRE_TRUST_PROXY` | `1` to take the client IP from `x-forwarded-for` |
| `POOL_SIZE` | database pool size (default `10`) |
| `DEV_BIND_ALL` | `1` to bind the dev server to `0.0.0.0` |

```sh
mix phx.gen.secret
openssl rand -base64 32
```

## Tasks

```sh
task install     # deps.get, assets.setup, npm ci
task update      # deps.update --all, npm update
task remove      # rm -rf _build deps assets/node_modules priv/static/assets cover
task setup       # install, SDE download, wormhole data, ecto.setup, sync_sde, assets.build
task migrate     # dev + test migrations, backfill, sync_sde
task dev         # stop, migrate, sync_sde, mix phx.server on $PORT
task start       # stop, prod migrate, assets, digest, detached prod server
task stop        # stop every server bound to this directory
task diagram     # docs/db-schema.md, docs/architecture.md
task audit       # mix hex.audit + mix sobelow --skip
```

```sh
task migrate:prod
task docker:install   # build ztripwire:local
task docker          # build and serve in the background
task docker:start
task docker:stop
task docker:remove
```

Options: `PORT=4000`, `DOCKER_IMAGE=ztripwire:local`, `DOCKER_DATA=ztripwire-data`, `NO_COLOR=1`.

## Deploy

```sh
export PHX_SECRET_KEY_BASE=$(mix phx.gen.secret)
export ZTRIPWIRE_CLOAK_KEY=$(openssl rand -base64 32)
export PHX_HOST=tripwire.example.com
export EVESSO_CLIENT_ID=...
export EVESSO_CLIENT_SECRET=...
export EVESSO_CALLBACK_URL=https://tripwire.example.com/auth/evesso/callback
task start
```

`task start` builds and launches the release detached, with `DATABASE_PATH` pointing at `priv/db/ztripwire-prod.db`.

```sh
task docker:start
docker logs -f ztripwire
```

```sh
task stop
task migrate:prod
```

```sh
tail -f logs/prod.log
curl -s localhost:4000/ | head -1
```

The detached server logs to `logs/prod.log`; `.env`, `logs/` and the database stay out of git.
