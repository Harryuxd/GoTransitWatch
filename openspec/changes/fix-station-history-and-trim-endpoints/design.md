# Design

## Context

Observed on 2026-11-23:
- Production log, 18:15 UTC: `[external-history] collection failed Historical source HTTP 403`.
- Redis: the snapshot key is gone; only the cadence key remains. With the eight-day expiry, the last success was on or before 2026-11-15.
- From the owner's Mac the same code fetches both pages, parses them and builds 583 trips across 7 lines. The parser and schema are sound.
- The publisher is behind Cloudflare. Whether it refuses our network, region or identity is unknown.
- `docs/external-train-history.md` already rules out access-control workarounds, and no reuse licence was found.

Consumers: the website station pages, and in the app Union platform guesses, trip details, the arrival forecast and the station sheet. The app overwrites its own good disk copy when it receives `available:false`.

## Goals / Non-Goals

**Goals:** survive a publisher outage or refusal for 30 days, make the cause visible, free a function slot.

**Non-Goals:** guaranteeing that the import resumes; that is the publisher's decision.

## Decisions

1. **Respect the 403.** Alternatives were changing the User-Agent, moving region, or importing from a home machine. All would route around a refusal, and the data feeds rider-facing guidance, so permission comes first. The owner contacts the publisher.
2. **30-day snapshot expiry in Redis (from 8).** The response already has a `stale` flag. The reader also checks `importedAt`, so the cutoff does not depend on expiry alone. A permanent key was rejected: month-old figures mislead.
3. **Separate status key**: `{status, attemptedAt, httpStatus}`, written on every attempt. The handler maps it to the coarse public status; raw errors stay in logs.
4. **Back-off by cause**: 24 h for 403/429, 1 h otherwise, using the existing cadence key. The existing lock stays.
5. **App keeps its last good copy**: an unavailable response does not replace a good disk copy less than 30 days old. This protects Union platform guesses while the server has none.
6. **Delete the assistant, rather than merge endpoints.** It is the only endpoint without a caller, and it is still able to spend the Gemini budget. This takes the server from 12 functions to 11. `maps-token`, `station-weather` and `stations` serve the website; `announcements` is the owner's admin page; `qa/report` has a script; the rest have app or scheduler callers.
7. **Limit test** counts files under `api/` that Vercel deploys as functions, so it runs with the normal server suite.

## Risks / Trade-offs

- [Publisher never allows access] → history stays unavailable; the status says so, and a follow-up can propose our own records.
- [The snapshot is already lost] → deploying this change alone does not bring history back; one successful import is needed.
- [An old build calls the assistant] → it was removed 2026-09-22, before the Ask GO-free releases; check request logs before deleting.
- [Stale figures mislead] → stale flag and 30-day cutoff.

## Migration Plan

Deploy the server, check `/api/stations/history` status and `/api/assistant` 404, then the owner removes assistant-only Vercel variables. Roll back by redeploying the previous build. The app change ships in the next TestFlight build and is independent.
