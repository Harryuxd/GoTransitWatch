# Shared navbar specification

## Scope and output plan
User explicitly requested updating current navbar on all existing website routes and exposing Android waitlist. Source https://flighty.com/android-waitlist. Destination existing /, /android-waitlist, /legal/privacy, /legal/terms, /trip. No new routes or framework. Root existing static project, no npm build/tsc; JS syntax check and Pages compilation apply.
Builder owns site/web/navigation.css, site/web/navigation.js, and a markup template at this artifact root/navigation.html. Parent integrates HTML and styles on existing routes. Do not edit other files.
Reference screenshot docs/design-references/flighty-com-bb03749e/android-waitlist-6d977009/nav-source-scrolled.png.

## DOM and interaction model
Scroll-driven navbar contraction, click-driven mobile menu. Static HTML header .gtw-nav contains .gtw-nav-shell, brand anchor .gtw-nav-brand (existing app icon + .gtw-nav-wordmark), desktop .gtw-nav-links, CTA .gtw-nav-cta, accessible menu button .gtw-nav-toggle, mobile .gtw-nav-menu hidden by default. Global dedicated gtw-* namespace. No inline handlers.

## Exact observed reference styles
At 1440px/y0: outer nav full width; inner nav 1000px wide, 56px high, padding 0 24px, transparent background, radius0, no shadow. Brand text systemUI 18px weight600; icon30px. Nav links 15px weight500 line30px.
At y750 settled: inner width717.633px, height56px, padding0 12px 0 24px, white background, radius50px. Shadow layers black.02: 0 0 0 1px; 0 1px 1px .5px; 0 3px 3px 1.5px; 0 6px 6px -3px; 0 12px 12px -6px; 0 24px 24px -12px. Brand container101→48px, wordmark61→1px hidden/overflow. Links443.633px remain visible. Source changes variant by scrollY33 (first observed near-top sample). Source animation is Framer JS layout spring, no CSS duration exposed; do not claim extracted duration.
At390/y0: nav390px, height56px, padding0 24px; desktop links hidden, logo and CTA with menu icon. Scrolled nav342px (24px inset each side), white pill; wordmark shrinks; menu opens white rounded panel in-place beneath bar with two columns of links. Source banner39px stays pinned above nav; our site has no banner, omit.

## Train adaptation to implement
Our full width max1140px, collapsed width900px to accommodate longer brand and 6 existing links. Height56px, fixed centered top16px, mobile top12px. Outer header fixed, no flow spacer; parent adds waitlist top padding to compensate previous80px in-flow header. Use scrollY>24px to .is-scrolled (documented chosen trigger within observed first33px). Smooth CSS width/max-width, background, radius, shadow and wordmark width/opacity with 360ms cubic-bezier(.22,1,.36,1); never scale text. Brand text collapse max-width200→0 and opacity1→0; collapse gap too.
Full navbar with brand left, links center, small Get the app pill right. CTA href /#how (real app download ID not available). Normal case text, letter-spacing:normal everywhere. Fonts inherit; scoped typography to avoid waitlist global button styles.
Links: About /#about; How it works /#how; Features /#features; FAQ /#faq; Android waitlist /android-waitlist; Contact mailto:harryux@outlook.com. Highlight Android current page aria-current=page via script path comparison.
Desktop >=1100px all links; mobile/tablet below1100px hide desktop links, show menu toggle, keep CTA. Add mobile Android waitlist shortcut visible outside menu when space permits (390px should show Android waitlist in menu at minimum). Menu grid2columns, touch targets44px, visible focus, toggle aria-expanded/aria-controls. Escape/outside click/selected link closes, restore focus to toggle on Escape; on desktop resize close menu. Avoid scroll blocking; close on scroll if desired only if safe. Opening menu should give white rounded header surface even at top. Do not trap focus for nonmodal disclosure. Respect reduced motion. No horizontal overflow at320/390/768/1440.
Use existing /assets/brand/app-icons/default.png (no downloaded assets). Inline SVG hamburger/close, no icon dependency. Preserve logo home link keyboard accessibility in compact state. All menu listeners scoped to .gtw-nav. Script guarded if header absent.
Provide readable CSS and JS; node --check navigation.js required. Parent will test browser, compile Pages, deploy. No new dependencies, no deployment by builder.
