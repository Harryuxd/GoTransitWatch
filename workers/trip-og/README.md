# gotrainwatch.ca trip link previews (Cloudflare Worker)

Dynamic **Open Graph** images and crawler HTML for shared trip URLs, while **Cloudflare Pages** (`site/web/`) serves the human-facing site.

| Path | Who | Behavior |
|------|-----|----------|
| `/trip/preview-v3.png?…` | Crawlers / OG | 1200×630 PNG (Live Activity style) |
| `/trip?…` | Crawler UA | Minimal HTML + `og:image` → preview URL with same query |
| `/trip?…` | Normal browser | Proxied to `PAGES_ORIGIN` (the `*.pages.dev` site) |
| `/trip/live.json?…` | Share page JS | Boarding platform JSON (Union → NextService → Schedule/Trip) |

## Setup

1. Install: `npm ci`
2. Log in: `npx wrangler login`
3. Deploy: `npm run deploy`
4. In **Cloudflare** → your zone → **Workers Routes**, add (worker runs **first**):

   - `gotrainwatch.ca/trip`
   - `gotrainwatch.ca/trip/preview-v3.png`
   - `gotrainwatch.ca/trip/preview.png`

5. Set `PAGES_ORIGIN` in `wrangler.toml` (or dashboard) to the Pages `*.pages.dev` origin if it changes.

## Dev

```bash
npm run dev
# PNG: http://localhost:8787/trip/preview-v3.png?v=1&from=UN&to=OA&depart=...&arrive=...&mode=train&trip=3817&line=LW
```

## Regenerate embedded logo

```bash
npm run embed-assets
```
