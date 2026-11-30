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

`task setup` generates the session and vault secrets under `priv/secrets/`, so `.env`
only needs the EVE SSO credentials.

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

`PHX_SECRET_KEY_BASE` and `ZTRIPWIRE_CLOAK_KEY` are generated into
`priv/secrets/<env>/` (directory `0700`, files `0600`) by `task secrets`, which
`task setup`, `task dev` and `task start` run automatically. Environment variables
still override the stored files, so leave them unset unless you are rotating or
restoring a key.

| Variable | Purpose |
|---|---|
| `PHX_SECRET_KEY_BASE` | optional override for cookie signing |
| `ZTRIPWIRE_CLOAK_KEY` | optional override for the refresh-token vault key |
| `EVESSO_CLIENT_ID` | EVE application client id |
| `EVESSO_CLIENT_SECRET` | EVE application secret (alias `EVESSO_SECRET_KEY`) |
| `EVESSO_CALLBACK_URL` | `http://localhost:4000/auth/evesso/callback` |

Generate the two secrets by hand only if you prefer to pass them as environment
variables:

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

Options: `DOCKER_IMAGE=ztripwire:local`, `DOCKER_DATA=ztripwire-data`,
`DOCKER_SECRETS=ztripwire-secrets`, `NO_COLOR=1`.

## Deploy

```sh
export EVESSO_CLIENT_ID=...
export EVESSO_CLIENT_SECRET=...
export EVESSO_CALLBACK_URL=https://tripwire.example.com/auth/evesso/callback
task start
```

On a fresh deployment, the first `task start` generates
`priv/secrets/prod/phx_secret_key_base` and `priv/secrets/prod/cloak_key` at mode
`0600`. Back that directory up together with `priv/db/ztripwire-prod.db`: losing the
Cloak key makes stored refresh tokens unreadable. Set
`PHX_SECRET_KEY_BASE`/`ZTRIPWIRE_CLOAK_KEY` only to override the stored files, for
example when restoring an existing deployment.

`task start` builds and launches the release detached, with the database at
`priv/db/ztripwire-prod.db`. To claim admin after the first login, enter the EVE
application client secret in the admin modal.

```sh
task docker:start
docker logs -f ztripwire
```

The container stores the generated secrets in the `ztripwire-secrets` volume;
`task docker:remove` deletes it along with the `ztripwire-data` database volume.

```sh
task stop
task migrate:prod
```

```sh
tail -f logs/prod.log
curl -s localhost:4000/health
```

The detached server logs to `logs/prod.log`; `.env`, `logs/` and the database stay out of git.

Production terminates TLS at a proxy: `force_ssl` rewrites on `x-forwarded-proto`,
`x-forwarded-host` and `x-forwarded-port` and emits `Strict-Transport-Security`, so the
proxy must set those headers. Probes use `/health`, which answers `200` without a session,
a database read or an ESI call.

Assets are served from digested names. Both deploy paths (`task start` and the Docker build)
run `mix phx.digest`, and the generated `-<hash>` copies and `.gz` variants are gitignored.
A production server started by hand with `mix phx.server` must run `mix assets.deploy`
first or the stylesheets and scripts will 404.

The Docker build pins the EVE static data export by build number and sha256
(`SDE_BUILD`/`SDE_SHA256` in `Dockerfile`). After an SDE refresh, read `buildNumber` from
`_sde.jsonl` inside the new archive and update both values before rebuilding. `task sde`
in development still follows the `latest` archive.

The cookie signing and encryption salts are compiled into `lib/ztripwire_web/endpoint.ex`,
and dev and prod use separate generated `secret_key_base` values under `priv/secrets/`, so
a development cookie is never valid against production.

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
caches, and the per-character refresh serialization are node-local. Run one instance, or
add external rate limiting and sticky LiveView routing before scaling out.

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
