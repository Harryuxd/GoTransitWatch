# Android waitlist output plan
Source: https://flighty.com/android-waitlist → /android-waitlist
App root: existing repository; static production site: site/web.
Site key: flighty-com-bb03749e; page key: android-waitlist-6d977009.
Reference screenshots: docs/design-references/flighty-com-bb03749e/android-waitlist-6d977009/.
Preserve existing homepage, trip routes, legal routes, archived legal-site, iOS project.
New page: site/web/android-waitlist/index.html, waitlist.css, waitlist.js.
New backend: functions/api/android-waitlist.js (Pages Function, discovered from repository root).
Existing shared CSS remains unchanged; new page styles are scoped to its own stylesheet.
Homepage gains links in navigation, hero, footer. Privacy gains waitlist-specific disclosure.
Customizations requested: train context, existing brand assets, working Android version, Discord email collection.
The existing site is plain HTML/CSS/JS without a build step. Retain its runtime rather than introduce a Next.js scaffold. Validate through Wrangler Pages function compilation, Node tests, browser QA.
No reference brand assets are shipped: Flighty plane/terminal imagery is replaced with an original CSS station sign and local GO transit watch icon.
