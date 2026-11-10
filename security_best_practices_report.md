# Security review: website and live-activity server

Date: 2026-11-10
Scope: `site/web` (static Cloudflare Pages site, vanilla JS) and `live-activity-server` (Vercel Node functions), focusing on the new station, weather, maps-token and announcement endpoints.

## Executive summary

No critical issues were found. Secrets (Apple keys, cron and admin secrets, Redis and Metrolinx keys) live in Vercel environment variables, not in the website or the new code. The admin announcement endpoint is well protected. The site has no DOM XSS sinks fed by untrusted data.

Six findings were fixed in this pass: one medium (error messages could leak internal details), one medium (no website CSP or framing protection), and four low. Three low or accepted items remain and are listed at the end.

## Medium

### 1. Server errors returned internal messages (fixed)
- Location: `live-activity-server/lib/auth.ts`, `handleError` (lines 65–81).
- Evidence: `sendJson(res, status, { error: error.message })` was used for every status, including 500.
- Impact: Upstream failures from Redis, APNs or Metrolinx could expose hostnames, configuration names or upstream responses to any caller.
- Fix: 5xx responses now return `"Internal error"`, and the detail is logged server-side with `console.error`. 4xx validation messages are unchanged. Covered by a new test in `tests/auth.test.ts`.

### 2. No Content Security Policy or clickjacking protection on the website (fixed)
- Location: `site/web/_headers` (the `/*` block).
- Evidence: Only `X-Content-Type-Options` and `Referrer-Policy` were set.
- Impact: Without a CSP, any future injection bug could load and run arbitrary scripts. Without framing headers, pages could be embedded and clickjacked.
- Fix: Added `Content-Security-Policy` (`script-src 'self' https://cdn.apple-mapkit.com https://static.cloudflareinsights.com; worker-src 'self' blob:; object-src 'none'; base-uri 'self'; frame-ancestors 'self'; form-action 'self'`), `X-Frame-Options: SAMEORIGIN`, and a restrictive `Permissions-Policy`.
- Verified: The homepage, stations directory, a station page, the Android waitlist, the trip page and the privacy page all loaded in Chromium under this policy with no CSP violations. Apple MapKit still rendered.

## Low

### 3. Secret comparisons were not constant-time (fixed)
- Location: `live-activity-server/lib/auth.ts`, `assertAuthorized` and `assertCronAuthorized` (the `secretsMatch` helper at lines 4–9, used at lines 23 and 36).
- Evidence: `token !== secret` and `token !== cronSecret`.
- Fix: Both now compare SHA-256 digests with `crypto.timingSafeEqual`. The existing auth tests pass.

### 4. Production issued MapKit tokens for localhost origins (fixed)
- Location: `live-activity-server/lib/maps-token.ts`, `allowedMapOrigin` (lines 3–14).
- Evidence: `http://localhost:8765` and `http://127.0.0.1:8765` were allowlisted in every environment.
- Impact: Any page served from those local origins could get valid MapKit JS tokens against the production key and spend its quota.
- Fix: Localhost origins are only allowed when `VERCEL_ENV !== "production"`. A test was added. As a side effect, local previews against the production API show the SVG fallback map.

### 5. Metrolinx API key hard-coded as a fallback (fixed in the server)
- Location: `live-activity-server/lib/go-transit.ts`, `metrolinxFetch` (lines 16–20).
- Evidence: The key was used whenever `METROLINX_API_KEY` was unset.
- Fix: The key is now read from the environment only, and requests fail closed when it is missing. `METROLINX_API_KEY` is confirmed set in Vercel production. The value was also removed from `memory.md`.
- Remaining: The same key is still in `Go Transit-Tracker/Models/Models.swift`, `workers/trip-og/src/metrolinx.ts` and `legal-site/lib/trip-status.mjs`. A key shipped inside the iOS app is effectively public, so treat it as non-secret. If abuse is a concern, register a separate server-only key and move the worker to an environment secret.

### 6. Duplicated or unspaced notice text (not a security issue)
These were functional fixes from the same session and are listed only for completeness. Notices are rendered with `textContent`, so feed content cannot inject markup.

## Remaining, accepted or low risk

- **Admin announcement page uses inline script and style.** `api/announcements/index.ts` line 24 has `script-src 'unsafe-inline'`. The page is static markup behind Basic auth with a secret of 32 or more characters, uses no `innerHTML`, and sets `frame-ancestors 'none'`. Acceptable; moving the script to a hashed or external file would tighten it.
- **MapKit JS is loaded without Subresource Integrity.** `site/web/stations/apple-map.js` line 11 loads Apple's floating `5.79.x` build, which cannot be pinned with SRI. The CSP limits script sources to Apple's CDN.
- **Public read-only APIs allow any origin.** `api/stations` and `api/station-weather` send `Access-Control-Allow-Origin: *`. They only return public data, validate station codes against the catalog, and are CDN-cached. There is no application-level rate limiting; the Vercel Firewall can add it if needed.
- **The maps-token Origin check can be bypassed by non-browser clients**, because the Origin header can be forged outside a browser. Tokens are short-lived (10 minutes) and origin-bound, so the risk is limited to quota use.

## Verification

- `npm run typecheck`: passed.
- `npm run test:notifications`: 109 of 109 tests passed, including 2 new security tests.
- `npm run test:fixture`: OK.
- Browser check of six site pages under the new CSP: no violations.
