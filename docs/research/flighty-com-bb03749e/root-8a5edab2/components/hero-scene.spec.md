# Hero Scene Specification (`hero-scene.spec.md`)

## Overview
- **Target files:** `site/web/index.html` (`section.fl-hero`), `site/web/flighty.css` (Hero block), `site/web/flighty.js`
- **Reference:** Flighty hero at 1440px (`hero-details.json`, `hero-scroll-states.json`, `slice-00-y0.png`, `hero-scroll-y200.png`)
- **Interaction model:** scroll-driven 4-stage sticky stage + clickable dock (dock scrolls to the stage)

## Flighty geometry (getComputedStyle / getBoundingClientRect, 1440px)
- Headline block 440px tall; H1 65px / 700 / -0.03em; lead 17px / 500 / rgba(0,0,0,.65), max-width 737px
- Scroll runway ("Hero Scrollable") 1322px; sticky "Mockup Sticky" 720px tall
- Hand + phone PNG 528x720 at x 523 (stage centre 720); phone screen 238.5x517.5 at x 590, y +13.5
- 10 notification cards, 5 rows x 2 columns, row pitch 99px, first row y +56, height 78.5px, white, padding 16, 40x40 icon
  - Left x offsets from centre / widths: -468/340, -504/384, -481/400, -558/384, -459/340
  - Right x offsets / widths: +62/400, +111/400, +156/325, +173/384, +119/340
  - Cards sit BEHIND the phone (right column icons are hidden under it)
  - Per stage, cards for that stage are opaque with shadow; others ~0.32 opacity, no shadow
- Dock: rgba(0,0,0,.85), radius 70, padding 3, icon + label buttons, active pill #FFE600 / black text, inactive rgb(201,201,201)
- Mobile (390): cards hidden; hand + phone and dock only; inactive dock buttons show icon only

## GO transit watch mapping
- Stages: Before you leave (Routes map) / At the station (Union board) / On the ride (My Trains live, dark #05010D) / Download (trip detail + side panels)
- Hand: generated `assets/flighty/hero-hand-iphone.webp` (822x1443); screen hole x 101..494, y 21..889 → `.fl-hand-screen` left 12.29%, top 1.455%, width 47.93%, height 60.22%
- Screens: `assets/screens/bare/*.webp` (bezel cropped 28/24/27/25 px from the 551x1125 trimmed frames)
- Card icons: app icon, GO line badge tiles (`.fl-go`), yellow platform chip (`.fl-chip`), PRESTO card
- Cards enlarged about 1.2x over Flighty at the owner's request: 96px tall, padding 20, 48px icons, 18/16px text, row tops 40/158/276/394/512, widths x1.2, left column keeps its inner edge behind the phone
- Breakpoints: ≤1260 stage scale .84, ≤1100 scale .72, ≤900 mobile layout
