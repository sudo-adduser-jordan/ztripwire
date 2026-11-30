# Changelog

## Unreleased

Experimental, off by default.

### Added

- Remote client mode (`ZTRIPWIRE_CLIENT=1`): sign in to an existing Tripwire server at
  `/connect`, read its mask list and chain over the PHP endpoints it already serves, and
  poll for changes. Chain rendering in the dashboard is not built yet.

## 0.0.1 — 2026-11-29

First release.

### Added

- Wormhole chain mapping: mask-scoped maps, multiple views per mask, tree layout,
  loop closure, branch collapse, placeholders for unmapped holes.
- Signature scanning: localized paste parser (en/fr/de/ja/ko/ru), wormhole type,
  leads, life and mass handling, stale detection, bulk select/copy/delete and
  per-system undo/redo.
- Notes per system with Markdown rendering, pinning, inline editing and a composer.
- Character tracking over ESI with presence, ship and location, single tracked
  character, automapper jump labelling and destination/open-in-game actions.
- EVE SSO login with JWT verification, per-character refresh tokens encrypted
  through Cloak, and multi-character sessions.
- Masks for personal, public, corporation and alliance chains, plus branding.
- Demo mode: an in-memory fixture served without touching the database.
- System widget with kill/jump charts, gate-neighbour navigation, favourites with
  jump-distance leaves and blue loot prices.
- Settings for themes, fonts, map geometry, widgets, layouts and chart preferences.
- Widget layouts: four presets plus per-character saved layouts.
- Read-only `/api` endpoints for signatures, wormholes, comments and statistics.
- Wide-event logging for requests, LiveView events, ESI calls and sync jobs.
- Task automation for install, setup, migrate, dev, prod start/stop, Docker,
  diagrams and audit.

### Changed

- ESI client caches responses per subject with ETag revalidation and enforces
  per-source rate budgets.

### Removed

- The unused Swoosh mailer.

### Security

- CSP with per-request nonce, COOP, permissions policy and `frame-ancestors 'none'`.
- CSRF state handling around the OAuth callback, signed session cookies, and
  `secure` cookies in production.
- IP rate limiting for `/api` and `/auth`, and a 1 MB request body cap.
- Available SSO scopes are checked before mask access is granted.
