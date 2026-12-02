# zTripwire

![Elixir](https://img.shields.io/badge/Elixir-1.19-4B275F?logo=elixir&logoColor=white)
![Phoenix](https://img.shields.io/badge/Phoenix-1.8-FD4F00?logo=phoenixframework&logoColor=white)
![LiveView](https://img.shields.io/badge/LiveView-1.2-FD4F00?logo=phoenixframework&logoColor=white)
![Ecto SQLite](https://img.shields.io/badge/Ecto-SQLite-003B57?logo=sqlite&logoColor=white)
![Ecto PostgreSQL](https://img.shields.io/badge/Ecto-PostgreSQL-4169E1?logo=postgresql&logoColor=white)
![Ecto MySQL](https://img.shields.io/badge/Ecto-MySQL-4479A1?logo=mysql&logoColor=white)
![Ecto SQL Server](https://img.shields.io/badge/Ecto-SQL%20Server-CC2927?logo=microsoftsqlserver&logoColor=white)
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

To build the image for PostgreSQL or MySQL, compile the adapter in with `DB_BACKEND` and pass `DATABASE_URL` at run time:

```sh
task docker:start DB_BACKEND=postgres DATABASE_URL=postgres://user:pass@host:5432/ztripwire
```

## Variables

| Variable | Purpose |
|---|---|
| `EVESSO_CLIENT_ID` | EVE application client id; required for SSO (demo mode works without it) |
| `EVESSO_CLIENT_SECRET` | EVE application secret (alias `EVESSO_SECRET_KEY`) |
| `EVESSO_CALLBACK_URL` | Overrides the request-derived callback URL; the registered dev URI is `http://localhost:4000/auth/evesso/callback`; set the public HTTPS URL behind a proxy |
| `COMMIT_HASH` | Deployment commit SHA recorded in every log event (`env.commit_hash`); Docker builds set it via `--build-arg COMMIT_HASH=$(git rev-parse HEAD)` (alias `GITHUB_SHA`) |
| `DATABASE_URL` | Selects the database backend: `postgres://…` or `mysql://…`; unset keeps the default SQLite files under `priv/db/` |
| `ZTRIPWIRE_DB_BACKEND` | Overrides the compiled adapter (`sqlite`, `postgres`, `mysql`) when the URL is only known at runtime, such as a prebuilt image |
| `ZTRIPWIRE_DB_SSL` | `1` enables TLS for Postgres/MySQL connections (`?ssl=true` in the URL also works) |
| `ZTRIPWIRE_TEST_DATABASE_URL` | Overrides the derived test database URL |
| `POOL_SIZE` | Pool size for network backends in production (default 10) |

## Databases

SQLite is the default and needs no configuration. Point `DATABASE_URL` at PostgreSQL or MySQL to run the same schema, migrations and queries on either backend:

```sh
export DATABASE_URL=postgres://postgres:postgres@localhost:5432/ztripwire_dev
task dev
```

| Backend | `DATABASE_URL` | Notes |
|---|---|---|
| SQLite (default) | unset | `priv/db/ztripwire-{dev,test,prod}.db` |
| PostgreSQL | `postgres://user:pass@host:5432/ztripwire_dev` | native booleans and partial indexes |
| MySQL / MariaDB | `mysql://user:pass@host:3306/ztripwire_dev` | MySQL 8.0.13+ or MariaDB 10.2+ for the generated-column index; connects as utf8mb4 |
| SQL Server | `sqlserver://…` | Recognized but not wired up yet; selecting it raises with a clear message |

The adapter is fixed at compile time because `Ecto.Repo` requires it in `use`, so the Taskfile checks `DATABASE_URL` against the compiled adapter and recompiles before `dev`, `test`, `migrate` and `start` when they differ; a bare `mix` command after switching backends raises with the fix (`mix compile --force`). A prebuilt image needs `--build-arg ZTRIPWIRE_DB_BACKEND=postgres` (or `mysql`) so the slug is compiled with the right adapter; `DATABASE_URL` itself is read at boot. Tests derive `<database>_test` (plus `_<partition>` for the parallel shards), so an exported dev URL never points the suite at live data. `task db:reset` drops, creates, migrates and seeds the selected backend. SQL Server support, including the TDS upsert rewrite, is the next step.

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
