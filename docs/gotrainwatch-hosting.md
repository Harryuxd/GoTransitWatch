# Transit Watch domains (Cloudflare Pages + Worker)

Public web for **GO transit watch** is a static site in this repo, hosted on **Cloudflare Pages**, with the **`workers/trip-og`** Worker handling dynamic trip link previews. Framer is no longer used.

| Path | Served by | Purpose |
|------|-----------|---------|
| `/` | Pages (`site/web/index.html`) | Marketing / download |
| `/android-waitlist` | Pages | Android launch waitlist |
| `/api/android-waitlist` | Pages Function | Validated signup → private Discord webhook |
| `/legal/privacy` | Pages | Privacy policy |
| `/legal/terms` | Pages | Terms & support |
| `/trip` (browser) | Worker → proxy to Pages | Shared trip recipient page |
| `/trip/live.json` | Worker | Live boarding platform (Metrolinx; same sources as trip detail) |
| `/trip` (crawler UA) | Worker | Per-trip OG HTML |
| `/trip/preview-v3.png` | Worker | Dynamic 1200×630 preview PNG |
| `/.well-known/apple-app-site-association` | Pages | Universal links (JSON) |

Source: [`site/web/`](../site/web/) (static HTML/CSS/JS, no build step). Worker: [`workers/trip-og/`](../workers/trip-og/).

## Hosting / deploy

- **Pages project:** `gotrainwatch-web`, output dir `site/web`, no build command.
  - CLI: `npx wrangler pages deploy site/web --project-name gotrainwatch-web --branch release/testflight-1.0`
  - Production branch: `release/testflight-1.0`. Deploying with `--branch main` creates a preview; it does not update the custom domain.
  - Default origin: `https://gotrainwatch-web.pages.dev`
- **Custom domains:** `gotrainwatch.ca`, `www.gotrainwatch.ca`, `gotransitwatch.ca`, and `www.gotransitwatch.ca` attached to the same Pages project. Both domain names serve the same deployment; the marketing site retains its existing canonical URLs. New iOS trip shares and trip-preview metadata use `gotransitwatch.ca`; both domains remain supported.
- **New domain activation:** Connected on October 20, 2026. Both `@` and `www` in the `gotransitwatch.ca` zone are proxied CNAMEs pointing to `gotrainwatch-web.pages.dev`. HTTPS checks passed on all four hostnames for the homepage, Android waitlist, legal pages, FAQ bundle, Apple association file, shared-trip page, live JSON, and preview PNG. The waitlist API also returned the expected validation response for an empty signup on all four hosts.
- **DNS (Cloudflare zone `gotrainwatch.ca`):** apex + `www` are proxied `CNAME` → `gotrainwatch-web.pages.dev` (apex via CNAME flattening). MX/TXT email records are unchanged.
- **Worker routes:** `/trip*` on all four hostnames (runs before Pages). `PAGES_ORIGIN` var points the human-browser proxy at `https://gotrainwatch-web.pages.dev` (the `*.pages.dev` host, to avoid a loop back through the zone).

## Apple Universal Links

Pages serves `site/web/.well-known/apple-app-site-association` directly as JSON (via `site/web/_headers`). No Framer "Pro well-known upload" workaround is needed.

1. Confirm `https://gotrainwatch.ca/.well-known/apple-app-site-association` returns JSON (no HTML wrapper, no redirect).
2. Xcode entitlements include both domains and their `www` aliases. The URL parser accepts all four HTTPS hosts and retains the existing custom URL schemes.
3. These app changes require a new iOS build to be installed. Older installed builds continue opening `gotrainwatch.ca` links in the app; new-domain links still offer the website and its Open in app button.

Apple's CDN may take up to 24 hours to pick up changes.

October 20 app migration validation: the actual Swift `TripShareLink` source passed a standalone compiled check (minimal model stubs) for new-domain generation, old/new/www parsing, preserved trip data, custom-scheme compatibility, and rejection of unsafe URLs. Worker preview tests and live crawler metadata checks passed for all four hosts. Added XCTest coverage in `TripShareLinkTests`; the full Xcode test attempt was stopped without a result while another project test job was running. Re-run that suite before releasing the next iOS build.

## Trip sharing

- New app share URLs: `https://gotransitwatch.ca/trip?v=1&...`. Previously shared `gotrainwatch.ca` URLs continue to work. The shared `TripShareLink.url` builder powers all `TripShareButton` placements.
- **Share sheet (from the app):** rich card is rendered in iOS (`TripShareButton`) — Live Activity style.
- **Link preview (paste URL in Messages):** the Worker serves per-trip HTML + a dynamic `og:image` for crawler UAs; normal browsers are proxied to the Pages `/trip` page, which renders the shared schedule from the query string (`site/web/trip/trip.js`).
- **Platform on the share page:** after load, `trip.js` calls `/trip/live.json` (Worker) for Union / NextService / Schedule/Trip boarding platform, shown as the same yellow chip as trip detail.

See [`workers/trip-og/README.md`](../workers/trip-og/README.md) for the preview pipeline.

## App Store Connect

The iOS app now uses these public URLs. Updating App Store Connect metadata is separate from the source change; old URLs remain available.

- Privacy: `https://gotransitwatch.ca/legal/privacy`
- Terms: `https://gotransitwatch.ca/legal/terms`

## Repo notes

- Static site: `site/web/` (production).
- Framer components and superseded site/framer assets have been removed; `legal-site/` remains archived (former Vercel handlers). Neither is deployed for production.

## Live Activity push

Background push for Live Activities still uses `live-activity-server/` (separate from the marketing site). That is not part of gotrainwatch.ca.

## Android launch waitlist

The site now includes a Pages Function in `functions/api/android-waitlist.js`. Deploy from the repository root to include it. `wrangler.toml` declares `WAITLIST_GUARD` (KV signup throttling and deduplication). Cloudflare Pages holds `ANDROID_WAITLIST_DISCORD_WEBHOOK` as an encrypted secret; it must never appear in static website files. The endpoint receives only explicit Android update signups. This collects consent and sends messages to Discord; emailing the list is a separate launch task. See [backend details](android-waitlist-backend.md).
