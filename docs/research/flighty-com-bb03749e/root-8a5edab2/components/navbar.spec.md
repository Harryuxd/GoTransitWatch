# Navbar & Top Announcement Specification (`navbar.spec.md`)

## Overview
- **Target files:** `site/web/index.html`, `site/web/styles.css`, `site/web/main.js`
- **Screenshot:** `docs/design-references/flighty-com-bb03749e/root-8a5edab2/slice-00-y0.png`
- **Interaction model:** Scroll-driven theme/collapse transitions + click-to-dismiss top promo bar + mobile drawer toggle

## DOM Structure
- `.fl-promo-bar` (full-width `36px` tall top announcement strip)
  - `.fl-promo-link` (`"NEW! GO transit watch is live on the App Store"` + `"Download Free →"`)
  - `.fl-promo-close` (`<button>` with `×` SVG)
- `.fl-header` (sticky header wrapper, `z-index: 100`)
  - `.fl-nav-pill` (`983px` max-width, `56px` height, `border-radius: 9999px`)
    - `.fl-nav-brand` (app icon `30x30px` + `"GO transit watch"` wordmark)
    - `.fl-nav-links` (`Live Tracking`, `Share Trips`, `Wrapped`, `Stations`, `FAQ`, `Android`)
    - `.fl-nav-cta` (pill button `"Get the app"` with phone SVG → App Store URL)

## Computed Styles (exact values)
- `.fl-promo-bar`: `height: 36px`, `background: linear-gradient(90deg, #0D1B4C 0%, #1D31DF 50%, #0D1B4C 100%)`, `color: #FFFFFF`, `font-size: 13px`, `font-weight: 600`
- `.fl-nav-pill` (State A - Top Light): `max-width: 983px`, `height: 56px`, `padding: 0 12px 0 18px`, `border-radius: 9999px`, `background: rgba(10, 10, 10, 0.035)`
- `.fl-nav-pill` (State B - Scrolled Light): `background: rgba(255, 255, 255, 0.88)`, `backdrop-filter: blur(20px)`, `box-shadow: 0 8px 32px rgba(0, 0, 0, 0.08)`, `border: 1px solid rgba(0, 0, 0, 0.06)`
- `.fl-nav-pill` (State C - Scrolled Dark, when viewport overlaps dark sections): `background: rgba(20, 16, 32, 0.84)`, `backdrop-filter: blur(20px)`, `border: 1px solid rgba(255, 255, 255, 0.12)`, `color: #FFFFFF`, `.fl-nav-cta` flips to `background: #FFFFFF; color: #000000`
