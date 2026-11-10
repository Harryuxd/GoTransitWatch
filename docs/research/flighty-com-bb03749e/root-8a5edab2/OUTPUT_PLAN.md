# Output Plan — `https://flighty.com/` → `site/web/index.html`

## Target & Route Mapping
- **Source URL:** `https://flighty.com/`
- **App root:** `/Users/harryoluarry/Go Transit-Tracker` (static production site at `site/web/`)
- **Site key:** `flighty-com-bb03749e`
- **Page key:** `root-8a5edab2`
- **Artifact root:** `docs/research/flighty-com-bb03749e/root-8a5edab2/`
- **Screenshot root:** `docs/design-references/flighty-com-bb03749e/root-8a5edab2/`
- **Asset root:** `site/web/assets/flighty-clone/` (plus existing mobile screens in `site/web/assets/screens/figma/` and brand assets in `site/web/assets/brand/`)
- **Destination route:** `site/web/index.html` (`/`), `site/web/styles.css`, `site/web/main.js`

## Preserved Existing Routes & Contracts
- `site/web/trip/index.html` (`/trip` shared-trip viewer & Cloudflare Worker proxy)
- `site/web/android-waitlist/index.html` (`/android-waitlist` + `functions/api/android-waitlist.js`)
- `site/web/legal/privacy/index.html` (`/legal/privacy`)
- `site/web/legal/terms/index.html` (`/legal/terms`)
- `site/web/404.html`
- `site/web/.well-known/apple-app-site-association` & `site/web/app-ads.txt`
- Smart App Banner `<meta name="apple-itunes-app" content="app-id=6761866826" />` on all pages
- Public App Store URL: `https://apps.apple.com/ca/app/go-transit-watch/id6761866826`
- JSON-LD `SoftwareApplication` and `FAQPage` structured data + `#faq-pro` / `faq-pro.js` compatibility

## Customizations Requested by User
1. Reverse-engineer and clone `https://flighty.com/` layout, typography, dark/light theme transitions, sticky scroll-driven hero, bento grids, and interactive states.
2. Use the existing GO transit watch mobile screens (`site/web/assets/screens/figma/*.png`) for all phone mockups.
3. Generate missing visual assets in the GO transit watch domain context (3D/rendered GO Bi-Level train, twilight Union Station / CN Tower control tower art, glowing GTHA rail network globe/map, 3D transit icons, and the closing multi-device commuter showcase).
