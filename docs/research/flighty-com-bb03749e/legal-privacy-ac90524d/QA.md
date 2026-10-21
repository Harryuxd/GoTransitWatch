# Legal page completion

Source https://flighty.com/legal/privacy → updated existing /legal/privacy and /legal/terms. All other routes preserved. One new route-scoped layout module (site/web/legal.css), one component spec (legal-layout.spec.md), two legal routes updated, 14 privacy sections and7terms sections preserved exactly. Zero external assets downloaded. Existing shared navbar and App Store badge retained. Existing legal main card and illustrated footer replaced with white long-form policy layout and simple link footer.

Source desktop1440 reading column956px, H148/52.8px600, body17/27.2px400, mobile H131/34.1px. Implementation matches those styles, with top padding144px to account for our navbar having no39pxannouncement. Source's Flighty policy text and unrelated footer links intentionally not copied; existing GO transit watch wording and update dates preserved.

Desktop/local screenshots reviewed. Computed956px reading column at1440px, 342px column at390px; no card border/shadow. Responsive checks390,768,320 pass with no horizontal overflow. Footer Terms link navigates to correct route; App Store SVG loads. Both policy bodies compared byte-for-byte with pre-edit snapshots and unchanged; #android-waitlist remains intact. Normal letter spacing and no em dashes introduced. No new runtime JS or backend changes.

This static site has no npm build script or tsc check. Cloudflare Pages compilation/deployment is the build check. No tests added for this reversible CSS/markup change; content preservation and browser layout/navigation checks provide relevant verification.

Production build and deploy succeeded: https://eddb7d27.gotrainwatch-web.pages.dev. Live custom-domain privacy page verified: white background,956px reading column,14preserved privacy sections, App Store badge loaded. Screenshot live-privacy-desktop.png captured. Both legal routes deployed together.
