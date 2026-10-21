# Waitlist page specification
Target: site/web/android-waitlist/index.html + waitlist.css.
Reference screenshots: namespaced docs/design-references folder.
Interaction: static page; click/submit-driven form. No scroll tabs.
DOM: header (logo, nav), main (hero sign, h1, intro, form; prose section), footer.
Extracted reference values: system UI; desktop h1 44px/52.8px weight 700, mobile 40px/48px; h2 32px/38.4px weight 700; body 18px/27px; hero text black .55 alpha; prose black .65 alpha. Form max-width 540px gap 16px; button black, radius 48px, 15px/18px weight 600. Hero container padding 380px 24px 80px; form group gap 32px.
Train adaptation: green/dark-green suspended sign, lime Android pictogram and northbound arrow; status caption IN DEVELOPMENT; title Android is on its way.; body GO transit watch is coming to Android. Live departures, platform updates, and a clearer commute — made for your phone. Join the waitlist and we’ll email you when it’s ready to board.
Form: email label (visible), placeholder you@example.com, button Join the waitlist. Explicit notice about Android updates and private team Discord. Link to privacy.
States: disabled Sending… during request; success form hidden and You’re on the list. message; non-OK/network error keeps input and allows retry. Native required/email validation plus server validation. Honeypot excluded from keyboard/AX.
Assets: existing /assets/brand/app-icons/default.png and /assets/figma/footer/train-scene.svg; original sign built in CSS, inline decorative Android and rail icons.
Responsive: desktop sign max 738px, hero 540px; tablet same centered composition; below 540px stacked 48px form controls; mobile sign typography scales and nav simplifies. No horizontal overflow.
Hover/focus: button background 160ms; visible 3px green focus ring; no required animation.
