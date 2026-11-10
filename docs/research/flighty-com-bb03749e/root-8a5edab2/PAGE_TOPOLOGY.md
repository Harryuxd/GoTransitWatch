# Page Topology — `https://flighty.com/` (`root-8a5edab2`)

## Overall Page Architecture
- **Viewport container:** Full-bleed `100%` width with seamlessly alternating light (`#FFFFFF`) and dark (`#05010D`) theme zones.
- **Content column max-width:** `1000px` centered (`margin: 0 auto`) for Bento feature grids and section headers; `1400px` for the 4-column Testimonials masonry wall; `1440px` for the Hero stage and closing device montage.
- **Typography:** `-apple-system, BlinkMacSystemFont, "SF Pro Display", "SF Pro Text", "Inter", sans-serif` for all UI and headlines; `"EB Garamond", Georgia, serif` italic `700/800` for award/editorial accents.

## Top-to-Bottom Section Map

| Order | Section ID / Name | Theme | Y Range (Ref) | Container Width | Interaction Model |
|---|---|---|---|---|---|
| 0 | `Announcement + Floating Navbar` | Adaptive Light/Dark | Sticky `top: 0` | `100%` / `983px` pill | Scroll-driven theme + dismissible promo bar + mobile menu |
| 1 | `Hero Scene` | Light `#FFFFFF` → Dark `#05010D` | `0..1762` | `1440px` (`737px` copy) | Sticky scroll-driven 4-stage showcase + clickable bottom segmented pill bar |
| 2 | `Media section` (Commuter Proof Grid) | Dark `#05010D` | `1762..2302` | `1000px` (4×2 grid of `241×164`) | Hover-to-reveal vibrant quote cards + looping video tiles |
| 3 | `Dark section` (Live Tracking & Delays Bento + Orbital Import) | Dark `#05010D` | `2302..5365` | `1000px` (`1000×480` + four `484×680` cards + `1000×444` orbital) | Scroll entrance + continuous orbital animation |
| 4 | `Friends Trips` (Live Trip Sharing & Alerts) | Light `#FFFFFF` | `5365..7048` | `1000px` (`1000×520` hero card + two `484×675` cards) | Static + hover elevation |
| 5 | `Transit Wrapped` (Passport / Ride History) | Light `#FFFFFF` | `7228..8793` | `1000px` (`1000×480` hero card + two `484×703` cards) | Static + split-flap counter display |
| 6 | `Stations & Network` (Airports equivalent) | Light `#FFFFFF` | `8973..10460` | `1000px` (`1000×480` dark cosmic card + two `484×680` cards) | Looping video/map preview + station detail cards |
| 7 | `Live Corridor Matrix` (TV Mode equivalent) | Light `#FFFFFF` | `10640..11099` | `1000px` | Station code status pill matrix + central 3D tower icon |
| 8 | `More Reasons` (2-Card Value Strip) | Light `#FFFFFF` | `11279..11607` | `1000px` (two `484×184` cards) | Static |
| 9 | `Testimonials Wall` (`Slider`) + `FAQ` (`#faq`) | Light `#FFFFFF` | `11607..12784` | `1400px` (4×`331px` cols) + `1000px` FAQ | Click-to-expand masonry wall + interactive `<details>` FAQ accordion |
| 10 | `Closing Device Montage & Footer` | Light `#FFFFFF` / `rgba(0,0,0,0.02)` | `12784..14131` | `1500px` montage + `1000px` 4-col footer | Static + hover links |
