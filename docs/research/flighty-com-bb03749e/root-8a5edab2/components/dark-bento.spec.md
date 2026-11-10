# Dark Bento & Press Grid Specification (`dark-bento.spec.md`)

## Overview
- **Target files:** `site/web/index.html`, `site/web/styles.css`, `site/web/main.js`
- **Screenshots:** `slice-02-y1700.png`, `slice-03-y2550.png`, `slice-04-y3400.png`, `slice-05-y4250.png`
- **Interaction model:** Hover-reveal quote tiles in `Media section` + Bento cards + continuous CSS orbital animation

## DOM Structure
1. **`.fl-media-section` (`background: #05010D`, `padding: 80px 0`):**
   - `.fl-media-grid` (`max-width: 1000px`, `grid-template-columns: repeat(4, 241px)`, `gap: 12px`)
   - 3 video preview tiles (`og-train-v2.mp4`, `og-site-v1.mp4`, `og-train-v1.mp4`) + 5 hover-quote tiles with `.fl-quote-hover` (`#FFFFFF`, `#C91A1A`, `#032AFF`, `#0A8935`, `#5200FF`).
2. **`.fl-dark-bento` (`background: #05010D`, `padding: 60px 0 120px`):**
   - `.fl-section-head--dark` (`max-width: 1000px`): `h2` (`56px/700`, white) + `p` (`22px/500`, `rgba(255,255,255,0.8)`).
   - **Card 1 (Full-width `1000x480px`, `border-radius: 24px`, purple/emerald glow border):**
     - Left copy (`32px/600` heading + `16px/500` body)
     - Right phone (`trip-detail-union-kitchener-light-trimmed.png`) + floating glowing callout badge (`"Platform 7 & 8 Posted"`, `"Train 3824 • Passing Weston GO on time"`).
   - **Card 2 (`484x680px`, starry navy):**
     - Copy (`"Where’s My Train? Live on the track."`) + `go-bilevel-train.webp` 3D render + live `"RUNNING ON TIME / LIVE GPS"` timeline card (`Union Station → Bloor GO → Weston GO → Bramalea GO → Kitchener GO`).
   - **Card 3 (`484x680px`, `union-tower-sunset.webp` background):**
     - Copy (`"Direct from Metrolinx."`) + glass disruption card (`"Lakeshore West • 15m delay"`, `"Track switch issue near Exhibition GO"`, `"Advisory from Metrolinx Operations"`).
   - **Card 4 (`484x680px`, warm orange/crimson gradient):**
     - Copy (`"First to know. First to board."`) + angled iPhone mockup (`my-trains-live-activity-dark-trimmed.png`).
   - **Card 5 (`484x680px`, deep emerald/obsidian gradient):**
     - Copy (`"Putting the ‘Pro’ in approachable."`) + tilted floating green data panel (`"Union Station to Kitchener GO"`, `"KI 3824 • Platform Departure in 14m"`, `"UN • Platform 7 & 8"`, `"12 coaches • $11.44 PRESTO"`).
   - **Orbital Subsection (`1000x444px`):**
     - 3 concentric rotating dotted rings (`255px`, `289px`, `421px`) + 3 central glowing icon tiles (Commute Routine Calendar, Nearest Station Radar, Siri & Shortcuts) + `h3` (`44px/700`: `"Start your commute in seconds"`) + white pill CTA (`"Give GO transit watch a try"`).
