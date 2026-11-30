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

## Demo mode

The landing page links to `/Jita`, which opens the dashboard against an in-memory
fixture instead of the database: a demo account with two alts and personal, public and
corporation masks, each with its own chain, signatures and notes. The demo opens on the
`Demo Corporation` mask, branded with the bundled default emblem
(`priv/static/images/alliance-default.png`); that mask carries the 27-system chain
with the `Demo` and `Trade Hub` tabs, while the personal `Private` mask holds the
6-system J150500 chain. Nothing is persisted and no ESI, EVE-Scout or session endpoint
is called, so every edit resets on reload. Favorites start on the W-space home plus Hek,
Perimeter and Sobaseki, so the map header's star hangs each favorite off every k-space
system on the chain, with that system's own jump count and a rebalanced tree (the gate
table comes from the SDE, so run `task sde` first). Branding, **Include Thera chain /
Refresh EVE-Scout**, **Set destination** and **Open in game** are simulated. Without SSO
credentials the demo button takes focus and the SSO link is disabled.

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
| `ZTRIPWIRE_CLIENT` | `1` enables the experimental remote client at `/connect` |
| `ZTRIPWIRE_CLIENT_ALLOWED_HOSTS` | comma-separated hosts the remote client may reach |
| `ZTRIPWIRE_CLIENT_ALLOW_HTTP` | `1` allows plain `http://` server addresses |
| `ZTRIPWIRE_CLIENT_POLL_MS` | remote poll interval (default `3000`) |
| `ZTRIPWIRE_CLIENT_READ_ONLY` | `0` lets the remote client write to a server |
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

## API

Four read-only endpoints share one token, sent as the `x-api-token` header and compared
against `TRIPWIRE_API`. With the variable unset every call answers `403`.

```
GET /api/signatures?mask_id=1
GET /api/wormholes?mask_id=1
GET /api/comments?mask_id=1
GET /api/statistics?mask_id=1
```

`mask_id` is required: a missing or non-integer id answers `400`, an unknown mask or one
not listed in `ZTRIPWIRE_API_MASKS` answers `404`, and an unset allowlist serves every
mask. The endpoints are limited to 60 requests per minute per client IP and answer `429`
with a `retry-after` header. Responses are JSON and never include encrypted tokens.

```sh
curl -s -H "x-api-token: $TRIPWIRE_API" "http://localhost:4000/api/signatures?mask_id=1"
```

## Remote client

> Experimental, off by default, and not the application's focus.

With `ZTRIPWIRE_CLIENT=1` the instance also serves `/connect`, where a visitor signs in
to an **existing Tripwire server** and reads its chain through this interface instead of a
chain of its own. Without the variable the route answers `404`, no client process is
started and nothing else about the instance changes.

Two deployments are supported by the same code:

- **Public client** — one instance, many visitors, each pointing at their own server.
  Every visitor's chain lives only in that connection's memory; nothing is written to the
  database and one visitor can never see another's chain.
- **Local client** — `task dev`, or a release, pointing at one server you own.

The client speaks the same PHP endpoints the Tripwire front end uses, over a
username/password sign-in, and it resolves system names, classes, statics, gates, zKill
history and blue-loot prices from **its own** SDE rather than from the remote server.

What works today: sign-in, session handling, the mask list, the full chain read
(signatures, wormholes, notes) and a delta poll with change counters. Rendering a remote
chain in the dashboard is not built yet — `/connect` reports what was read.

Security is not optional here, because accepting an arbitrary address is an SSRF surface:

- `ZTRIPWIRE_CLIENT_ALLOWED_HOSTS` restricts which hosts may be reached. When it is set,
  every other host is refused. When it is unset any **public** host is allowed and
  loopback, link-local, private and reserved addresses are refused, so a LAN server needs
  to be named in the allowlist.
- Addresses must be `https://` unless `ZTRIPWIRE_CLIENT_ALLOW_HTTP=1`.
- Credentials are never persisted — not in the database, not in the session, not in a log.
  The connection lives in memory and is gone when the process stops.
- `ZTRIPWIRE_CLIENT_READ_ONLY` defaults to read-only; writes to a remote server are opt-in.

A deployed client reaches the server from **this** process, not from the visitor's browser,
so the server must be reachable from wherever this instance runs. An instance behind a
corporate VPN cannot be reached from a public deployment.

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
curl -s localhost:4000/health
```

The detached server logs to `logs/prod.log`; `.env`, `logs/` and the database stay out of git.

Production terminates TLS at a proxy: `force_ssl` rewrites on `x-forwarded-proto` and emits
`Strict-Transport-Security`, so the proxy must set that header. Probes use `/health`, which
answers `200` without a session, a database read or an ESI call.

Assets are served from digested names. Both deploy paths (`task start` and the Docker build)
run `mix phx.digest`, and the generated `-<hash>` copies and `.gz` variants are gitignored.
A production server started by hand with `mix phx.server` must run `mix assets.deploy`
first or the stylesheets and scripts will 404.

The Docker build pins the EVE static data export by build number and sha256
(`SDE_BUILD`/`SDE_SHA256` in `Dockerfile`). After an SDE refresh, read `buildNumber` from
`_sde.jsonl` inside the new archive and update both values before rebuilding. `task sde`
in development still follows the `latest` archive.

The cookie signing and encryption salts are compiled into `lib/ztripwire_web/endpoint.ex`,
and `config/dev.exs` ships a fixed development `secret_key_base`, so a development cookie
is never valid against production.

## Development

```sh
mix test                 # SQLite sandbox against priv/db/ztripwire-test.db
mix precommit            # compile --warnings-as-errors, deps.unlock --unused, format, test
mix test --cover
task audit               # mix hex.audit + mix sobelow --skip, review the findings
task diagram             # docs/db-schema.md, docs/architecture.md
```

CI runs format, unused-dependency, warnings-as-errors, test, audit and asset-build steps on
every push and pull request to `main`.

## Scaling and limits

The app is designed for a single instance. Rate-limit counters, the ESI response and token
caches, and the per-character refresh serialization are node-local even with `dns_cluster`
configured. Run one instance, or add external rate limiting and sticky LiveView routing
before scaling out.

## Data and attribution

`priv/data/wormhole_statics.json` is the player-collected statics dataset from
[astriania/ztripwire](https://github.com/astriania/ztripwire) (MIT), earlier hosted at
[bitbucket.org/daimian/tripwire](https://bitbucket.org/daimian/tripwire); see
`priv/data/README.md`. System, region and type data come from CCP's EVE Online static data
export, and the EVE fonts, logos, images and effect glyphs are CCP hf. assets used under
EVE Online's third-party policy. This repository does not currently include a license file.

## Documentation

- `docs/db-schema.md` — Mermaid `erDiagram` of every table.
- `docs/architecture.md` — supervision tree and module layers.
- `priv/data/README.md` — static data sources and regeneration.
