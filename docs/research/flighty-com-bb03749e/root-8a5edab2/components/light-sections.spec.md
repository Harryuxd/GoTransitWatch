# Light Feature Sections Specification (`light-sections.spec.md`)

## Overview
- **Target files:** `site/web/index.html`, `site/web/styles.css`, `site/web/main.js`
- **Screenshots:** `slice-06-y5100.png` through `slice-16-y13600.png`
- **Interaction model:** Static bento cards + station pill matrix + expandable Testimonials masonry wall + `<details>` FAQ accordion

## Sections Included
1. **Section 4 — Share Your Ride (`#friends`, `max-width: 1000px`):**
   - `h2` (`56px/700`): `"Share your ride with friends and family."`
   - Full-width card (`1000x520px`, `#F2F7F4`, `border-radius: 20px`): left copy (`#002111` `32px/600`) + 2 angled overlapping phones (`routes-map-union-kitchener-light-trimmed.png`, `trip-detail-union-kitchener-light-trimmed.png`).
   - 2 bottom cards (`484x675px`, `#F2F7F4`):
     - Left: `"Get perfectly-timed notifications for every leg of your trip."` (`#08A85B`) + 3 stacked notification cards (`"Boarding at Union Station • Platform 7"`, `"Get off at Bramalea GO next"`, `"Welcome to Kitchener GO! • Tap off PRESTO"`).
     - Right: `"Share rich trip cards that actually look good."` (`#08A85B`) + shared-trip preview card (`routes-lakeshore-exhibition-union-light-trimmed.png`).
2. **Section 5 — Transit Wrapped & Ride History (`#wrapped`, `max-width: 1000px`):**
   - `h2` (`56px/700`): `"Look back on your rides with Transit Wrapped"`
   - Full-width card (`1000x480px`, `#F6F5F8`, `border-radius: 20px`): `"A hall of fame for your GO commute."` + overlapping phones (`my-trains-live-map-light-trimmed.png`, `routes-union-brampton-light-trimmed.png`).
   - 2 bottom cards (`484x703px`):
     - Left (`#FAFAFA`): `"Marvel at your most-ridden corridor. Keep track of your top lines, stations, and fleet."` + `"Most ridden train"` → `"MPI MP40PH-3C"` (`"142 rides • 118 hours"`) + `go-bilevel-train.webp` + `"Frequented Corridor: Lakeshore West · 12-Coach Bi-Level"`.
     - Right (`linear-gradient(180deg, #120036 0%, #250160 100%)`): `"Add up every ride and hour on the rails."` + `GO transit watch | 2026 Wrapped` header + split-flap board (`1 4 2 HRS` + `3,840 KM` + `71 STATIONS`).
3. **Section 6 — Stations & Network (`#stations`, `max-width: 1000px`):**
   - `h2` (`56px/700`): `"Know what’s happening at any station. Right now."`
   - Full-width dark cosmic card (`1000x480px`, `gtha-rail-globe-dark.webp` + `union-departures-dark-trimmed.png`): `"Browse Live Station Departures Across the GTHA"`.
   - 2 bottom cards (`484x680px`, `#FAFAFA`):
     - Left: `"Know What Could Disrupt Your Commute"` + `service-alerts-light-trimmed.png` & `station-detail-kitchener-facilities-light-trimmed.png`.
     - Right: `"Every Line, Bus & Reference Map"` + confetti accents + `fr-line-bus-list-light-trimmed.png` & `settings-transit-maps-light-trimmed.png`.
4. **Section 7 — Live Corridor Matrix (`#live-matrix`, `max-width: 1000px`):**
   - Station code pill rows (`UN`, `EX`, `MI`, `PC`, `OA`, `BU`, `AL`, `HA`, `SCTH`, `NI`, `DA`, `SC`, `EG`, `GU`, `PIN`, `AJ`, `WH`, `OS`, `BL`, `WE`, `MA`, `BE`, `BR`, `MP`, `GE`, `AC`, `GL`, `KI`, `DW`, `RU`, `MP`, `KC`, `AU`, `NE`, `BA`, `RH`, `GO`, `BM`, `AG`, `MK`, `UI`, `CE`, `ST`, `DI`, `CO`, `ER`, `SR`, `ME`, `LI`, `ML`, `UP`) with red/green live indicator dots + central `signal-tower-3d-icon.webp` (`186x220px`) + `h3` (`44px/700`: `"Monitor Union Station & every corridor live"`) + blue pill CTA (`#007BFF`).
5. **Section 8 — More Reasons (`max-width: 1000px`):**
   - `h3` (`40px/700`): `"More reasons you’ll want GO transit watch on your next trip"` + 2 side-by-side `484x184px` cards (`"30-day free preview."` and `"Privacy first."`).
6. **Section 9 — Testimonials Masonry Wall (`max-width: 1400px`) + FAQ (`#faq`, `max-width: 1000px`):**
   - 4-column masonry grid (`331px` columns) with expand/collapse black pill CTA + existing `#faq-pro` FAQ section.
7. **Section 10 — Closing Device Montage (`devices-ecosystem-montage.webp`) & 4-Column Footer (`#footer`):**
   - `h3` (`48px/700`): `"Have a nice ride!"` + black pill CTA + `devices-ecosystem-montage.webp` (with the attached Metrolinx PRESTO card) + 4-column Flighty-style footer with location badges (`Toronto`, `Kitchener`, `Hamilton`).
