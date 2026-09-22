# gotrainwatch.ca (Framer only)

Public web for **Go train watch** is entirely on Framer at **https://gotrainwatch.ca**.

| Path | Purpose |
|------|---------|
| `/` | Marketing / download |
| `/legal/privacy` | Privacy policy |
| `/legal/terms` | Terms & support |
| `/trip` | Shared trip recipient page (code component) |

## Apple Universal Links

1. In Framer: **Site settings → General → Well-known files** (Pro plan).
2. Upload `site/framer/apple-app-site-association` from this repo (no file extension).
3. Set path **`/.well-known/apple-app-site-association`**.
4. Publish. Confirm `https://gotrainwatch.ca/.well-known/apple-app-site-association` returns JSON (no HTML wrapper, no redirect).
5. Xcode entitlement: `applinks:gotrainwatch.ca` (already in the app).

Apple’s CDN may take up to 24 hours to pick up changes.

## Trip sharing

- App share URLs: `https://gotrainwatch.ca/trip?v=1&...`
- **Share sheet (from the app):** rich card is rendered **in iOS** (`TripShareButton`) — Live Activity style. This is the preview senders see when they tap Share.
- **Link preview (paste URL in Messages):** iMessage/WhatsApp crawlers read **static HTML** from Framer. They do **not** run your React code or read `?from=` / `?to=` query params.

### Framer social preview (fix the “Swift template” card)

1. **Site settings → General →** set site title/description to **Go train watch** (not the Swift template defaults).
2. Open page **`/trip` → Page settings → Social** (or SEO): set **social image** to `site/framer/og-trip-share.png` from this repo (1200×630 Live Activity–style card).
3. Publish.

That gives every `/trip?...` link the **correct branded image and title**, but **one image for all trips** — not Union→Oakville vs Brampton→Union per URL.

### Per-trip dynamic previews (Cloudflare Worker)

Framer cannot generate per-URL Open Graph tags. Use **`workers/trip-og/`**:

- `GET /trip/preview-v2.png?…` → Live Activity–style PNG (1200×630)
- `GET /trip?…` with a **crawler** User-Agent → HTML with `og:image` pointing at that PNG (same query string)
- `GET /trip?…` in a normal browser → proxied to Framer (`FRAMER_ORIGIN`)

Deploy and route setup: see [`workers/trip-og/README.md`](../workers/trip-og/README.md).

The `/trip` **web page** (humans in Safari) still loads the Framer code component and shows the shared schedule from the query string.

## App Store Connect

- Privacy: `https://gotrainwatch.ca/legal/privacy`
- Terms: `https://gotrainwatch.ca/legal/terms`

## Repo copies

- Framer component sources: `framer-components/`
- `legal-site/` is **archived** (former Vercel handlers); do not deploy for production.

## Live Activity push

Background push for Live Activities still uses `live-activity-server/` (separate from the marketing site). That is not part of gotrainwatch.ca.
