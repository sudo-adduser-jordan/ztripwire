# Changelog

## Unreleased

### Added

- PostgreSQL and MySQL as first-class database backends: set `DATABASE_URL` to
  `postgres://…` or `mysql://…` and the same schema, queries and migrations run
  there; SQLite remains the default when it is unset.
- `task db:reset` to drop, create, migrate and seed the selected backend.
- Gigalixir deployment as an Elixir release: pinned buildpacks and toolchain,
  a build-time `mix ztripwire.download_sde` step, `Ztripwire.Release` tasks for
  migrations and system-data backfill, `gigalixir:*` tasks and a `deploy` job in
  CI.
- `SECRET_KEY_BASE` is used as the session secret when `PHX_SECRET_KEY_BASE` is
  unset, and `ZTRIPWIRE_SDE_PATH` overrides the SDE archive location.
- README badges for every supported database.
- Signature paste accepts Tripwire table rows (comma-separated), importing site
  types, scan and life timestamps, wormhole leads, and life/mass statuses.

### Changed

- Clicking the system name in the top bar opens the favorites menu, the same list reached from the system widget's `...` button.
- The top bar player count links to the Tranquility status page on eve-offline.net.
- Chain map lines are dashed only for end-of-life and expiring wormholes; unidentified hole codes stay neutral and solid, and the signature table reads its life state from the stored expiration.
- SSO login and "Add character" buttons are no longer rendered when EVE SSO credentials are unset.
- Removed the markdown-formatting demo note from the seeded welcome notes.
- Signature tables in narrow containers lead with Status, Name, Type, Life and Age columns; the Name column is wider.
- Shortened the blue loot buyer label to "Buyer: Nj" followed by the buyer system.
- A wormhole signature appears on the destination node's bottom line as its three signature letters (for example `ABC`), prefixed by the saved name when one is entered (`Waypoint - ABC`). The chain root stays blank unless its signature has a saved name, which is then shown alone and is not clickable.
- The system effect icon is inset evenly from the node's left and top edges so it sits inside the node and clear of the border.
- Removed automatic mask pruning: corporation and alliance masks are no longer
  deleted when characters change corporation or are removed. The startup prune,
  its retry loop and the `masks_pruned` log events are gone, so startup no longer
  queries `characters` before migrations have run.
- Production applies migrations at boot before the web node starts, so a fresh
  Gigalixir database is ready without a separate bootstrap job. CI deploys on a
  push to `main` without waiting for the test job.
- All migrations squashed into a single `create_initial_schema` baseline, so an
  existing SQLite database under `priv/db/` must be reset once (`task db:reset`).
- Array columns (`scopes`, `statics`, `chart_hidden`, `favorite_systems`,
  `services`) store JSON through `Ztripwire.EctoTypes.List`, which is portable
  across every backend.
- The SDE archive path is resolved at runtime, including inside a release, and
  migrations read the backend from the compiled repo adapter so they run without
  the build-time config module.
- Common theme section in Settings → Themes with Nord, Dracula, Gruvbox, Tokyo Night,
  Catppuccin, One Dark, Solarized Dark and Everforest color schemes.
- Chain map lines are neutral unless a wormhole is frigate-sized, mass destabilized,
  mass critical, end of life, expiring, unidentified or a stargate; jump mass only
  changes their thickness. The legend now documents every line and node cue.
- The signature table remembers its sort column, direction and column order per
  character.
- The map zoom stops at 200%.
- All dashboard modal boxes share the same slightly translucent, blurred
  background instead of only the edit modals being translucent.
- Personal masks are scoped per EVE account instead of one shared global
  Private mask, so separate logins no longer see each other's chain.
- Known space hides detached systems with no signatures, characters, notes,
  favorites or links, and reconcile prunes those empty rows.
- Selected solar systems highlight ephemeral known-space nodes and favorite
  leaves as well as chain systems, and the map header shows off-chain names.

### Fixed

- Unknown wormhole placeholders no longer stay hidden after their chain reconnects:
  a new link reveals the whole connected component, stale duplicate placeholders are
  pruned, and the map is relaid out so newly visible placeholders get a position.
- Unlabelled and `????` wormholes pair by signature id across systems, so a hole
  already connected to a known system (for example Joamma) no longer creates an extra
  unknown node, and each node footer and signature-table row shows its own signature
  and destination instead of reusing the first unlabelled one.
- Pasting signatures while a known-space character node or favorite leaf is selected now resolves the real solar system instead of attempting to write to
  the ephemeral node and crashing with a foreign-key constraint error.
- Ore and combat anomalies show their site type instead of the generic "Anomaly"
  label.
- Deleting signatures no longer crashes when a system has several connections
  with the same wormhole code. Deleting unknown-code holes also drops their
  connections.
- Pasting wormhole signatures no longer auto-creates extra links when the source
  system already has a real connection for that code, and orphaned Tripwire links
  are pruned during the post-paste sync.
- Tripwire pastes lay out newly added systems immediately instead of waiting for
  the next page load.
- Chain map row guides span the full map width at every zoom level instead of
  drifting right when the view is panned out.
- Stable `K162` and untested wormhole links no longer take an inferred jump-mass
  color, so they stay neutral.
- Signature life status is read from the stored `:utc_datetime` expiration, so the
  edit form prefills `<1h`/`critical` instead of always `stable`.
- Malformed widget layouts fall back to the default coordinates instead of
  crashing the dashboard, and numeric `phx-value` parsing ignores non-string
  payloads.
- Merging an unknown system into an existing one is transactional, so a failed
  merge cannot leave orphaned signatures, stats or connections behind.
- Clicking an unknown placeholder node opens the wormhole signature that leads
  to it for editing, or adds one on the connected side, without selecting the
  node or patching the URL to `/unknown`.
- Adding a wormhole signature, typed or not, creates its unknown placeholder
  node on the map immediately instead of waiting for a paste or reload.
- Expired signatures are pruned with the hourly activity sync, so expired holes
  no longer keep their connections on the chain.
- Corporation and activity syncs run outside the `SyncServer` process, and an
  activity failure is logged instead of crashing the server.
- Stopping a poller clears its viewer bookkeeping, so a re-added viewer keeps the
  poller at the fast interval.
- Signature paste rows that fail to write are logged instead of silently skipped.
- Token cache writes and deletes are no-ops when the cache is not running.
- The container health check follows redirects.
- The chain map opens two zoom-out steps wider than before and labels that view
  100%, with the zoom percentage readout restored between the zoom buttons.
- Every map reset now centers the home system horizontally, even when favorite
  or known-space nodes stretch the chain past the viewport, and panning can no
  longer drag the view away from that home-centered position.
- Known space keeps every chain system plus systems with their own signatures or
  a visible character, and hides stale systems with neither; the map updates as
  characters hide or reveal themselves.
- Edit modals highlight the focused top border with the same light EVE-blue
  gradient and glow as focused grid items instead of a flat dark info blue.
- Wormhole links created by overview pastes, a signature's "leads to" target and
  automapper jumps now add the far-side wormhole signature on the connected
  system, mirroring Tripwire's paired-signature model, so a linked system no
  longer shows an empty signature list. Re-pasting or re-saving keeps one
  counterpart per code.
- Opening a wormhole signature or toggling a sticky note now ignores ids from
  another mask instead of reading or writing that chain.
- Notes saved from the map store the owning mask id, and existing null note
  mask ids are backfilled.
- Occupant badges follow ephemeral known-space nodes by solar system id instead
  of disappearing when the real chain row is hidden.

### Removed

- Dead ESI, SDE, session and component helpers, including the unused input,
  button, header and release SDE task wrappers.

## 0.0.1 — 2026-11-30

First release.

### Added

- Wormhole chain mapping: mask-scoped maps, multiple views per mask, tree layout,
  loop closure, branch collapse, placeholders for unmapped holes.
- Signature scanning: localized paste parser (en/fr/de/ja/ko/ru), wormhole type,
  leads, life and mass handling, stale detection, bulk select/copy/delete and
  per-system undo/redo.
- Permanent gate signatures that link stargate neighbours, with off-chain k-space
  systems promoted onto the map through a bounded gate route.
- Notes per system with Markdown rendering, pinning, inline editing and a composer.
- Character tracking over ESI with presence, ship and location, per-character map
  visibility, automapper jump labelling and destination/open-in-game actions.
- EVE SSO login with JWT verification, per-character refresh tokens encrypted
  through Cloak, and multi-character sessions.
- Masks for personal, public, corporation and alliance chains, plus branding.
- Demo mode: an in-memory fixture served without touching the database.
- System widget with kill/jump charts, gate-neighbour navigation, favourites with
  jump-distance leaves and blue loot prices.
- Settings for themes, fonts, map geometry, widgets, layouts and chart preferences.
- Widget layouts: three presets plus per-character saved layouts.
- Wide-event logging for requests, LiveView events, ESI calls and sync jobs.
- Task automation for install, setup, migrate, dev, prod start/stop, Docker,
  diagrams and audit.
- Docker image published at `ghcr.io/sudo-adduser-jordan/ztripwire:0.0.1` and `:latest`.

### Fixed

- Every character registered to the account now shows on the map unless it is
  toggled off, instead of only the single tracked character.
- Characters parked in an off-chain system keep their occupant badge when Known
  space renders that system as a view-only node.
- Signatures can be added or pasted on any catalog system, including W-space
  systems and systems not on the chain, without a "Select a system first" flash.
  Off-chain systems are materialized as detached map roots.
- A `/:system_name` URL resolves even when the chain is empty, and switching to
  an empty mask or map no longer leaves a stale system name in the path.
- Scan pastes reach signature import even while the topbar system search has
  focus; single-line system-name pastes still go to the search field.
- The EVE-Scout overlay stays view-only and no longer writes Thera systems or
  connections into the map database.
- Empty maps no longer seed Jita on creation.
- Layout presets keep the map and signatures visible, and layout cards share one
  width.
- The dashboard grid stays readable before it initializes and after a reconnect;
  opening a modal no longer jumps the page scroll.
- Favorites are capped at ten, with route searches bounded by the settled roots.
- Rendered 5xx responses log the exception behind the error.

### Changed

- Tracking is a per-character map visibility flag; the topbar name and system
  follow the logged-in character.
- A one-time migration resets `characters.tracked` so characters hidden by the
  old single-tracking rule become visible again.
- ESI client caches responses per subject with ETag revalidation and enforces
  per-source rate budgets.
- The page background moved into the Theme tab, and native overlays follow the
  selected light or dark mode.

### Removed

- The unused Swoosh mailer.
- The read-only `/api` endpoints for signatures, wormholes, comments and
  statistics.

### Security

- CSP with per-request nonce, COOP, permissions policy and `frame-ancestors 'none'`.
- CSRF state handling around the OAuth callback, signed session cookies, and
  `secure` cookies in production.
- IP rate limiting for `/auth`, and a 1 MB request body cap.
- Available SSO scopes are checked before mask access is granted.
- The two acknowledged Cloak advisories, CVE-2026-95105 and CVE-2026-94206, affect
  the AES-CTR cipher and the PBKDF2 Ecto field; neither is used here.

### Upgrading

- Back up `priv/db/ztripwire-prod.db` and `priv/secrets/prod/` before the first
  start: stored refresh tokens need the original Cloak key.
- The first start applies migrations that reset tracked characters, purge legacy
  EVE-Scout imports and backfill gate signatures.
- Run one instance: rate-limit counters, ESI caches and refresh serialization are
  node-local.
- Pull the image with `docker pull ghcr.io/sudo-adduser-jordan/ztripwire:0.0.1`,
  mount volumes at `/app/priv/db` and `/app/priv/secrets`, and set the `EVESSO_*`
  variables and `EVESSO_CALLBACK_URL`. A TLS proxy must set `x-forwarded-proto`,
  `x-forwarded-host` and `x-forwarded-port`.
