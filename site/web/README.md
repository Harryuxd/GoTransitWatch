# gotransitwatch.ca · static site (Cloudflare Pages)

Public website for **GO transit watch**. Plain static HTML/CSS/JS (no build step).

Website monetization uses Google AdSense through the root Pages middleware.
See [account setup, consent and activation](../../docs/website-adsense.md).
Deploy from the repository root to include Pages Functions; static-only hosting
does not include the advertising integration.

| Path | File |
|------|------|
| `/` | `index.html` (marketing) |
| `/legal/privacy` | `legal/privacy/index.html` |
| `/legal/terms` | `legal/terms/index.html` |
| `/android-waitlist` | `android-waitlist/index.html` + scoped CSS/JS (Android signup) |
| `/stations/` | `stations/index.html` + scoped map, table and public operational data |
| `/trip` | `trip/index.html` + `trip/trip.js` (shared-trip recipient page) |
| `/.well-known/apple-app-site-association` | universal links (served as JSON via `_headers`) |
| `/.well-known/assetlinks.json` | Android App Links for `/trip` (Play signing, upload and debug key fingerprints) |

## Deploy

Cloudflare Pages project, **no build command**, output directory = this folder (`site/web`).

- Dashboard: Workers & Pages → Create → Pages → connect repo → build output `site/web`.
- CLI: `npx wrangler pages deploy site/web --project-name gotrainwatch-web`

Then add custom domains `gotransitwatch.ca` and `www.gotransitwatch.ca` to the Pages project.

## Trip link previews

Dynamic per-trip Open Graph images + crawler HTML for `/trip*` are served by the
**`workers/trip-og`** Worker (route `gotransitwatch.ca/trip*`), which runs before Pages.
Human browsers are proxied by that Worker to this site's `*.pages.dev` origin.
See `workers/trip-og/README.md`.

## Local preview

```bash
npx serve site/web      # or: python3 -m http.server -d site/web 8000
```

## Android waitlist

`/android-waitlist` is a Flighty-inspired, train-themed signup page. The homepage links to it in the navigation, hero, and footer. Signups POST to `functions/api/android-waitlist.js` at the repository root; deploy from the repository root so Wrangler includes the Function. `wrangler.toml` declares the `WAITLIST_GUARD` KV binding. The `ANDROID_WAITLIST_DISCORD_WEBHOOK` secret is configured in Cloudflare Pages, never in the public assets.

For a full local preview (with the Function), use the installed Wrangler:

```sh
workers/trip-og/node_modules/.bin/wrangler pages dev site/web --port 8788
```

Local secrets go in the ignored `.dev.vars` file at the repository root. Static-only preview commands above display the page but cannot accept signups. See [backend setup and behavior](../../docs/android-waitlist-backend.md).
