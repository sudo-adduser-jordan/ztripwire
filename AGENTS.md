# Agent Instructions

## External References

| Need | Source |
|---|---|
| Upstream reference (PHP) | https://bitbucket.org/daimian/tripwire |
| Gigalixir platform docs | https://www.gigalixir.com/docs/ |
| EVE ESI docs | https://developers.eveonline.com/docs/ |
| ESI best practices | https://developers.eveonline.com/docs/services/esi/best-practices/ |
| Setup, env vars, task list, deploy | `README.md` |
| CI steps and pinned versions | `.github/workflows/ci.yml` |
| Release notes | `CHANGELOG.md` |
| Generated assets (run `task diagram`) | `assets/demo.gif`, `assets/schema.svg`, `assets/architecture.svg` |

## Stack

Elixir ~> 1.19 / Phoenix ~> 1.8 / LiveView / Ecto + SQLite (`ecto_sqlite3`), PostgreSQL (`postgrex`) or MySQL (`myxql`) selected by `DATABASE_URL` / Bandit / Cloak (`ZTRIPWIRE_CLOAK_KEY`) / Ueberauth EVE Online. Compiled paths: `lib` plus `test/support` in test (`mix.exs`).

## Commands

| Task | Command |
|---|---|
| Full suite | `mix test` |
| Single file | `mix test path/to/file_test.exs` |
| Parallel shards | `task test:parallel PARTITIONS=4` |
| Format + warnings-as-errors + tests | `mix precommit` |
| First-time setup | `task setup` |
| Dev server (port 4000) | `task dev` |
| Prod server / stop | `task start`, `task stop` |
| Migrations | `task migrate`, `task migrate:prod` |
| Dependency + security audit | `task audit` (`mix hex.audit`, `mix sobelow --skip`) |
| Regenerate demo GIF and diagrams | `task diagram` |

## Key Conventions

- No `#` comments in Elixir, Taskfile, or other source; `#{...}` interpolation is not a comment. Put explanations in `README.md`.
- Commits: `tag: statement of change` with `add|update|remove|move|feature|fix`, no body, current branch, no push.
- Browse `localhost:4000`, not `127.0.0.1`: SSO callback is registered for `http://localhost:4000/auth/evesso/callback`.
- Secrets live in `priv/secrets/<env>/` and `.env` (mode 0600); prod refuses a new Cloak key when `priv/db/ztripwire-prod.db` exists.
- `GET /health` must stay session/repo/ESI free; Docker `HEALTHCHECK` and `serve-prod` poll it.
- CSP `connect-src` is `'self'` plus the request-derived LiveView socket origin — never bare `ws:`/`wss:`.
- Tests clear the global ETS ESI cache and quota counters; log tests must not write to real `./logs/`.
