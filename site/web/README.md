# gotrainwatch.ca · static site (Cloudflare Pages)

Public website for **GO transit watch**. Plain static HTML/CSS/JS (no build step).

| Path | File |
|------|------|
| `/` | `index.html` (marketing) |
| `/legal/privacy` | `legal/privacy/index.html` |
| `/legal/terms` | `legal/terms/index.html` |
| `/trip` | `trip/index.html` + `trip/trip.js` (shared-trip recipient page) |
| `/.well-known/apple-app-site-association` | universal links (served as JSON via `_headers`) |

## Deploy

Cloudflare Pages project, **no build command**, output directory = this folder (`site/web`).

- Dashboard: Workers & Pages → Create → Pages → connect repo → build output `site/web`.
- CLI: `npx wrangler pages deploy site/web --project-name gotrainwatch-web`

Then add custom domains `gotrainwatch.ca` and `www.gotrainwatch.ca` to the Pages project.

## Trip link previews

Dynamic per-trip Open Graph images + crawler HTML for `/trip*` are served by the
**`workers/trip-og`** Worker (route `gotrainwatch.ca/trip*`), which runs before Pages.
Human browsers are proxied by that Worker to this site's `*.pages.dev` origin.
See `workers/trip-og/README.md`.

## Local preview

```bash
npx serve site/web      # or: python3 -m http.server -d site/web 8000
```
