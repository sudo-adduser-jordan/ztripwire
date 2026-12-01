# zTripwire

![Elixir](https://img.shields.io/badge/Elixir-1.19-4B275F?logo=elixir&logoColor=white)
![Phoenix](https://img.shields.io/badge/Phoenix-1.8-FD4F00?logo=phoenixframework&logoColor=white)
![LiveView](https://img.shields.io/badge/LiveView-1.2-FD4F00?logo=phoenixframework&logoColor=white)
![Ecto SQLite](https://img.shields.io/badge/Ecto-SQLite-003B57?logo=sqlite&logoColor=white)
![Bandit](https://img.shields.io/badge/Bandit-1.15-1F2D3D)
![EVE SSO](https://img.shields.io/badge/EVE%20Online-SSO-2E5C8A)
[![CI](https://github.com/sudo-adduser-jordan/ztripwire/actions/workflows/ci.yml/badge.svg)](https://github.com/sudo-adduser-jordan/ztripwire/actions/workflows/ci.yml)

Wormhole chain mapping for EVE Online: maps, signatures, notes and live character tracking over ESI.

## Quick start

```sh
task start
```

## Variables

| Variable | Purpose |
|---|---|
| `EVESSO_CLIENT_ID` | EVE application client id |
| `EVESSO_CLIENT_SECRET` | EVE application secret (alias `EVESSO_SECRET_KEY`) |
| `EVESSO_CALLBACK_URL` | `http://localhost:4000/auth/evesso/callback` |

## Tasks

```sh
task install     # deps.get, assets.setup, npm ci
task update      # deps.update --all, npm update
task remove      # rm -rf _build deps assets/node_modules priv/static/assets cover
task setup       # install, SDE download, wormhole data, ecto.setup, sync_sde, assets.build
task migrate     # dev + test migrations, backfill, sync_sde
task dev         # stop, migrate, sync_sde, mix phx.server on port 4000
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

## Deploy

# Local

```sh
export EVESSO_CLIENT_ID=
export EVESSO_CLIENT_SECRET=
export EVESSO_CALLBACK_URL=https://tripwire.example.com/auth/evesso/callback
cp
task start
```

# Docker

```sh
task docker:start
docker logs -f ztripwire

task stop
task migrate:prod

tail -f logs/prod.log
curl -s localhost:4000/health
```
