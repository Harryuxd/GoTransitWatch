# Proposal

## Why

`/api/stations/history` returns `available:false` because the publisher (data.gotrain.cc) answers our server with HTTP 403, and the last good copy expired after eight days. Separately, the server uses all 12 functions Vercel Hobby allows, and one of them (`/api/assistant`) is dead, so the next endpoint would block deploys.

## What Changes

- Keep the last good history snapshot for 30 days, labelled stale, so a blocked import does not blank the feature. Data older than that stays unavailable.
- Record why the last import failed and when, and expose a coarse status in the history response.
- After a 403 or 429, wait 24 hours before asking the publisher again instead of one hour.
- Treat the 403 as a refusal: no disguised identity, proxying, or moving the request to another network. Resuming imports depends on the publisher allowing it.
- **BREAKING (unused):** remove `/api/assistant` and its budget code. Ask GO was removed from the app on 2026-09-22; no app, site or script calls it.
- Keep the other 11 endpoints: each has a caller or is the admin announcement page.
- Add a check that fails before deploy when the server exceeds 12 functions.

**Out of scope:** scraping another source, recording our own per-trip history, upgrading Vercel, and app UI redesign.

## Capabilities

### New Capabilities
- `station-history`: what riders and clients get from train history, including when the publisher is unavailable or refuses access. No change to Free or Pro gating.
- `server-api-surface`: which server endpoints exist and the limit on how many can be deployed.

### Modified Capabilities

None.

## Impact

- `live-activity-server`: `lib/external-history.ts`, `lib/station-history-handler.ts`, `api/assistant/`, `lib/assistant-budget.ts`, tests and docs.
- Vercel: the `GEMINI_API_KEY` and any assistant-only variables become unused; the owner removes them.
- iOS and website: existing decoders ignore added fields; existing empty states remain.
- The Redis key keeps its name. There is nothing to migrate, since the snapshot has already expired; history returns only after one successful import.
