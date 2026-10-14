# gotrainwatch.ca (Cloudflare Pages + Worker)

Public web for **GO transit watch** is a static site in this repo, hosted on **Cloudflare Pages**, with the **`workers/trip-og`** Worker handling dynamic trip link previews. Framer is no longer used.

| Path | Served by | Purpose |
|------|-----------|---------|
| `/` | Pages (`site/web/index.html`) | Marketing / download |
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
- **Custom domains:** `gotrainwatch.ca` and `www.gotrainwatch.ca` attached to the Pages project.
- **DNS (Cloudflare zone `gotrainwatch.ca`):** apex + `www` are proxied `CNAME` → `gotrainwatch-web.pages.dev` (apex via CNAME flattening). MX/TXT email records are unchanged.
- **Worker route:** `gotrainwatch.ca/trip*` (runs before Pages). `PAGES_ORIGIN` var points the human-browser proxy at `https://gotrainwatch-web.pages.dev` (the `*.pages.dev` host, to avoid a loop back through the zone).

## Apple Universal Links

Pages serves `site/web/.well-known/apple-app-site-association` directly as JSON (via `site/web/_headers`). No Framer "Pro well-known upload" workaround is needed.

1. Confirm `https://gotrainwatch.ca/.well-known/apple-app-site-association` returns JSON (no HTML wrapper, no redirect).
2. Xcode entitlement: `applinks:gotrainwatch.ca` (already in the app).

Apple's CDN may take up to 24 hours to pick up changes.

## Trip sharing

- App share URLs: `https://gotrainwatch.ca/trip?v=1&...`
- **Share sheet (from the app):** rich card is rendered in iOS (`TripShareButton`) — Live Activity style.
- **Link preview (paste URL in Messages):** the Worker serves per-trip HTML + a dynamic `og:image` for crawler UAs; normal browsers are proxied to the Pages `/trip` page, which renders the shared schedule from the query string (`site/web/trip/trip.js`).
- **Platform on the share page:** after load, `trip.js` calls `/trip/live.json` (Worker) for Union / NextService / Schedule/Trip boarding platform, shown as the same yellow chip as trip detail.

See [`workers/trip-og/README.md`](../workers/trip-og/README.md) for the preview pipeline.

## App Store Connect

- Privacy: `https://gotrainwatch.ca/legal/privacy`
- Terms: `https://gotrainwatch.ca/legal/terms`

## Repo notes

- Static site: `site/web/` (production).
- Framer components and superseded site/framer assets have been removed; `legal-site/` remains archived (former Vercel handlers). Neither is deployed for production.

## Live Activity push

Background push for Live Activities still uses `live-activity-server/` (separate from the marketing site). That is not part of gotrainwatch.ca.
