# Extracted Behaviors — `https://flighty.com/` (`root-8a5edab2`)

## 1. Top Announcement Bar & Floating Pill Navbar (`Desktop Navbar`)
- **Interaction model:** Scroll-driven state transitions + click-to-dismiss announcement bar + mobile drawer toggle.
- **Announcement bar:**
  - Height: `36px`, full viewport width, `background: linear-gradient(90deg, #16093E 0%, #2B1278 50%, #16093E 100%)`.
  - Contains centered link (`13px`, weight `600`, `#FFFFFF`) and right-aligned close button (`24x24px` `×`). Clicking `×` hides the bar and collapses top offset.
- **Floating Navbar (`nav`):**
  - Fixed/sticky at top (`z-index: 100`).
  - **State A (`scrollY < 20`, `Light Desktop`):** Container width `983px`, height `56px`, background `rgba(10, 10, 10, 0.035)`, `backdrop-filter: blur(12px)`, `border-radius: 9999px`, text `rgb(0, 0, 0)`.
  - **State B (`scrollY >= 20`, Light Sections, `Light Desktop - Collapsed`):** Compact floating pill with `background: rgba(255, 255, 255, 0.86)`, `backdrop-filter: blur(20px)`, `box-shadow: 0 8px 32px rgba(0, 0, 0, 0.08)`, `border: 1px solid rgba(0, 0, 0, 0.06)`, text `rgb(0, 0, 0)`, CTA button `background: rgb(0, 0, 0)`, text `rgb(255, 255, 255)`.
  - **State C (Over Dark Sections: Hero State 3/4 + `Media section` + `Dark section`, `Dark Desktop - Collapsed`):** Floating pill switches to `background: rgba(20, 16, 32, 0.82)`, `border: 1px solid rgba(255, 255, 255, 0.12)`, text `rgb(255, 255, 255)`, CTA button `background: rgb(255, 255, 255)`, text `rgb(0, 0, 0)`.
  - **Transition:** `transition: background-color 0.3s ease, color 0.3s ease, box-shadow 0.3s ease, border-color 0.3s ease`.

## 2. Sticky Scroll-Driven Hero Scene (`Hero Scene`)
- **Interaction model:** Hybrid scroll-driven (`IntersectionObserver` / scroll thresholds inside a `1762px` tall container) AND click-driven via the sticky `Bottom Bar` segmented control (`529x43px`, `border-radius: 70px`, `background: rgba(0, 0, 0, 0.85)`, `backdrop-filter: blur(16px)`).
- **4 States:**
  1. **State 1 (`Before fly` / "Before you leave", `scrollY: 0..180`):**
     - Hero background: `#FFFFFF` (Light).
     - Active bottom pill: Tab 1 (`background: #FFE600`, text `#000000`, `border-radius: 999px`).
     - Phone screen shows pre-trip route planner / map (`routes-map-union-kitchener-light-trimmed.png`).
     - Floating notification cards (10 total, 5 left, 5 right): Pre-departure cards are `Active` (`opacity: 1`, `filter: blur(0px)`, elevated shadow `0 12px 32px rgba(0,0,0,0.08)`); other stage cards are `Disabled` (`opacity: 0.28`, `filter: blur(1.5px)`, `transform: scale(0.96)`).
  2. **State 2 (`At the airport` / "At the station", `scrollY: 180..560`):**
     - Hero background: `#FFFFFF` (Light).
     - Active bottom pill: Tab 2 (`background: #FFE600`, text `#000000`).
     - Phone screen transitions to live station/platform departures (`union-departures-light-trimmed.png`).
     - Floating notification cards: Station/platform cards become `Active` (`opacity: 1`, crisp); pre-departure cards dim to `Disabled`.
  3. **State 3 (`After fly` / "On the ride", `scrollY: 560..880`):**
     - Hero background transitions to `#05010D` (`rgb(5, 1, 13)`).
     - Dim background UI card collage (`opacity: 0` → `opacity: 0.26`) fades in behind the phone.
     - Active bottom pill: Tab 3 (`background: #FFE600`, text `#000000`).
     - Phone screen transitions to dark-mode Live Activity / ride tracking (`my-trains-live-activity-dark-trimmed.png`).
     - Floating notification cards switch to dark-glass / arrival & transfer cards.
  4. **State 4 (`Download`, `scrollY >= 880` or clicking "Download"):**
     - Hero background remains `#05010D`.
     - Active bottom pill: Tab 4 (`Download`, `background: #FFE600`, text `#000000`).

## 3. Press & Commuter Proof Grid (`Media section`)
- **Interaction model:** Hover/focus-triggered card reveal + click-to-toggle audio on video tiles.
- **Layout:** `1000px` centered grid, 4 columns × 2 rows (`241x164px` tiles, `gap: 12px`). Outer corners of the 2×4 block use `16px` radius; inner corners use `8px` radius.
- **Video tiles (3 tiles):** Play muted looping video with darkened overlay and emblem; hovering brightens video (`opacity: 0.45` → `0.85`).
- **Quote tiles (5 tiles):** Default state shows `background: rgba(255, 255, 255, 0.05)` with monochrome badge centered. On `:hover` / `:focus-within`, `Fill Color` layer fades in (`opacity: 0` → `1`, `transition: opacity 0.25s ease`) with vibrant brand fill (`#FFFFFF`, `#C91A1A`, `#032AFF`, `#0A8935`, `#5200FF`) and `24px/700` quote text + colored drop glow (`Solid Shadow`).

## 4. Orbital "Start in Seconds" Animation (`Dark section` footer)
- **Interaction model:** Continuous CSS keyframe rotation on 3 concentric dotted SVG rings (`Small Circle` `255px`, `Medium Circle` `289px`, `Big Circle` `421px`) rotating slowly in alternating directions around the 3 central icon tiles.

## 5. Testimonials Masonry Wall (`Slider`)
- **Interaction model:** Click-to-expand (`Desktop - Collapsed` → expanded view).
- **Default state:** `max-height: 720px`, `overflow: hidden`, bottom gradient fade mask (`linear-gradient(180deg, rgba(255,255,255,0) 55%, #FFFFFF 100%)`), floating black pill CTA (`452x48px`, `background: #000000`, `border-radius: 9999px`) centered near bottom.
- **Expanded state:** Clicking the pill removes the `max-height` clamp and fade mask to reveal all cards in the 4-column masonry layout, toggling the button label to `"Show fewer reviews −"`.
