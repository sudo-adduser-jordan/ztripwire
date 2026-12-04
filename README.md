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

### Gigalixir

Gigalixir runs the app as an Elixir release. `.buildpacks` pins the Elixir, Phoenix static and releases buildpacks; `elixir_buildpack.config` pins Elixir 1.19.4 with OTP 28.5.0.2, and `phoenix_static_buildpack.config` pins Node 24.23.0. The build runs `mix ztripwire.download_sde && mix ztripwire.extract_sde`, so the release ships with the SDE archive plus the extracted JSONL files under `priv/sde/extracted`, and the system catalog, gate map and SDE store all load from files at boot without any `sde_*` database rows.

Gigalixir provides `PORT`, `SECRET_KEY_BASE` and, after `pg:create`, `DATABASE_URL`. The Ecto adapter is compiled in, so set `ZTRIPWIRE_DB_BACKEND` before the first deploy:

```sh
gigalixir create -n ztripwire
gigalixir pg:create
gigalixir config:set ZTRIPWIRE_DB_BACKEND=postgres
gigalixir config:set ZTRIPWIRE_DB_SSL=1
gigalixir config:set POOL_SIZE=2
gigalixir config:set PUPPETEER_SKIP_DOWNLOAD=true
gigalixir config:set ZTRIPWIRE_CLOAK_KEY="$(head -c 32 /dev/urandom | base64 | tr -d '\n')"
gigalixir config:set EVESSO_CLIENT_ID=...
gigalixir config:set EVESSO_CLIENT_SECRET=...
gigalixir config:set EVESSO_CALLBACK_URL=https://ztripwire.gigalixirapp.com/auth/evesso/callback
git push gigalixir main
gigalixir ps
```

The app applies migrations at boot in `Application.start/2` via `Ztripwire.Release.migrate/0`, so a fresh database has its schema before the web node starts serving requests; no separate bootstrap job is required. The migration is idempotent and runs again on every deploy. `task gigalixir:bootstrap` (`gigalixir run ... Ztripwire.Release.migrate()`) and `task gigalixir:seed` remain available for explicit runs, as does `gigalixir ps:migrate` (`task gigalixir:migrate`) on a live node.

The same steps are available as `task gigalixir:deploy`. Pushes to `main` also deploy through the `deploy` job in CI when `GIGALIXIR_EMAIL` (URI encoded) and `GIGALIXIR_API_KEY` are set as repository secrets.

Notes:

- SQLite cannot be used on Gigalixir because the filesystem is ephemeral; `ZTRIPWIRE_DB_BACKEND=postgres` must be set before the build that produces the release.
- The free tier database allows two connections, so keep `POOL_SIZE=2`. The SDE reads from the extracted JSONL files instead of the database, so no extra rows are needed.
- `PHX_SECRET_KEY_BASE` is optional on Gigalixir because `SECRET_KEY_BASE` is used when it is unset.
- If the logs show `FATAL 28000 (invalid_authorization_specification) no pg_hba.conf entry`, the release cannot authenticate to Postgres: compare `gigalixir config:get DATABASE_URL` with the current `gigalixir pg:info` output (a stale URL after a database clone or credential rotation causes exactly this) and check the database allows connections from the app. Boot migrations mean the app does not become healthy until the database accepts connections and the schema is current.
- A `DATABASE_URL selects X but this release was compiled with Y` error at boot means the slug was built without `ZTRIPWIRE_DB_BACKEND`; set it with `gigalixir config:set` and push again so the release compiles the matching adapter.
- `PUPPETEER_SKIP_DOWNLOAD=true` keeps the asset build from downloading Chromium for the diagram-only development dependencies.
- LiveView WebSockets use an explicit production origin allowlist because the Gigalixir proxy rewrites the request port; set `ZTRIPWIRE_ALLOWED_ORIGINS` to your custom domain(s) if you add one.

## Variables

| Variable | Purpose |
|---|---|
| `EVESSO_CLIENT_ID` | EVE application client id; required for SSO (demo mode works without it) |
| `EVESSO_CLIENT_SECRET` | EVE application secret (alias `EVESSO_SECRET_KEY`) |
| `EVESSO_CALLBACK_URL` | Overrides the request-derived callback URL; the registered dev URI is `http://localhost:4000/auth/evesso/callback`; set the public HTTPS URL behind a proxy |
| `SECRET_KEY_BASE` | Used as the session secret when `PHX_SECRET_KEY_BASE` is unset; Gigalixir sets it for you |
| `ZTRIPWIRE_ALLOWED_ORIGINS` | Comma-separated LiveView/WebSocket origins allowed in production; defaults to `https://ztripwire.gigalixirapp.com`. Development and tests keep request-derived origin checks. |
| `COMMIT_HASH` | Deployment commit SHA recorded in every log event (`env.commit_hash`); Docker builds set it via `--build-arg COMMIT_HASH=$(git rev-parse HEAD)` (alias `GITHUB_SHA`) |
| `ZTRIPWIRE_SDE_PATH` | Overrides the SDE archive location; defaults to `priv/sde/eve-online-static-data-latest-jsonl.zip`, resolved inside the release when one is running |
| `ZTRIPWIRE_SDE_DIR` | Overrides the extracted SDE directory the store loads at boot; defaults to `priv/sde/extracted` (`mix ztripwire.extract_sde` keeps it current) |
| `DATABASE_URL` | Selects the database backend: `postgres://…` or `mysql://…`; unset keeps the default SQLite files under `priv/db/` |
| `ZTRIPWIRE_DB_BACKEND` | Overrides the compiled adapter (`sqlite`, `postgres`, `mysql`) when the URL is only known at runtime, such as a prebuilt image |
| `ZTRIPWIRE_DB_SSL` | `1` enables TLS for Postgres/MySQL connections (`?ssl=true` or `?sslmode=require` in the URL also works). Postgres uses `verify_none`: traffic is encrypted but the server certificate is not verified |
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
task setup       # install, secrets, log dirs, SDE download, wormhole data, ecto.setup, extract_sde, assets.build
task migrate     # dev + test migrations, secrets, backfill, extract_sde
task dev         # stop, secrets, deps.get, assets.setup, npm ci when missing, SDE refresh, ecto.setup, extract_sde, asset build, mix phx.server on port 4000
task start       # stop, SDE refresh, prod migrate/backfill/extract, assets, digest, detached prod server
task stop        # stop every server bound to this directory
task test        # mix test
task test:parallel PARTITIONS=4  # parallel OS-process partitions
task diagram     # assets/demo.gif, assets/schema.svg, assets/architecture.svg
task audit       # mix hex.audit + mix sobelow --skip
```

`task diagram` needs ffmpeg and Playwright's Chromium (`npx playwright install chromium` in `assets/`); it boots a temporary dev server, so it also needs a migrated dev database.

```sh
task migrate:prod   # production migrations, backfill, extract_sde
task docker:install # build ztripwire:local
task docker         # build and serve in the background (same as docker:start)
task docker:start
task docker:stop
task docker:remove
task gigalixir:deploy    # push the current branch to the Gigalixir remote
task gigalixir:bootstrap # migrate and backfill on a fresh Gigalixir app
task gigalixir:migrate   # run production migrations on the running Gigalixir node
task gigalixir:seed      # backfill map systems on Gigalixir
```

![Database schema](assets/schema.svg)

![Architecture](assets/architecture.svg)
