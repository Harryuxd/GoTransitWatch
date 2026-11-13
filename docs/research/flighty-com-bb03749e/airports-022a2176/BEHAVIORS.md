# Behaviors observed
Scroll: geographic map behind flow table; fixed header at top, 72px tall; table column header sticks at top:72px. Header shifts to white bordered state after scrolling, transition 200ms ease-in-out. Native scrolling, no Lenis detected.
Search looks like centered pill and opens via label. Browser font extension interfered with overlay extraction; do not invent an exact source dialog. Adaptation uses direct station search with keyboard / or Cmd+K focus.
Source Live/Today toggle and region select are click-driven, rows navigate to detail routes; source TV mode is separate route, out of customized GO scope.
Desktop 1440: map ~510px tall, page margin 24px, rounded white table surface, heading 40px/46px 700, inner padding40px, rows48px; zebra backgrounds, radius8px.
Tablet768: heading remains40px but wraps, table uses horizontal overflow.
Mobile390: map~422px, title24px, 24px horizontal panel padding, toolbar wraps, horizontally scrollable table.
Hover: logo opacity 1→.8,200ms ease-in-out. Row pointer, pale gray background. Source numeric cells tabular.
Full-page screenshot encoder failed; viewport reference captures saved at1440,768,390. Source map tile layer initially blank desktop, loaded at mobile.

## November 10 interaction update
Source browser inspection used the requested in-app Browser. Search is a modal opened by a button/keyboard shortcut. Desktop dialog outer max580px/padding24; inner532px and radius20. Mobile390 inner342px. Scale .9 + opacity0 enter/exit to1/1,150ms cubic-bezier(.4,0,.2,1). White faded backdrop. Search result station adaptation retains own branded GO marks.
Directory source fixed map stays behind the moving content sheet; sticky column heading top72. A background sheet scale1.07 was observed after scrolling. Precise scroll interpolation and JS library could not be confirmed; no Lenis root class present, script extraction returned403. Our equivalent uses passive native scroll +requestAnimationFrame, background-only scale1–1.07, reduced-motion alternative, 200ms header color transition and native smooth anchors. No wheel interception.
Miami weather: local time + inline small weather icon/temperature in identity. Current Weather lower card has Metric/Imperial switching, large temp,72px icon and weather detail rows. Source aviation-specific VFR/cloud ceiling/METAR content is intentionally replaced with real station current weather (humidity, feels-like, wind/gusts, visibility, UV). Meteocons native animated SVGs, static alternative for reduced motion.
