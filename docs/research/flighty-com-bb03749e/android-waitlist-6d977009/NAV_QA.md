# Navbar and typography completion

Source: https://flighty.com/android-waitlist navbar.
Destination updates: /, /android-waitlist, /legal/privacy, /legal/terms, /trip.
All existing routes preserved and updated in place as explicitly requested. No new routes or assets.

1 shared navbar component (static markup replicated across 5 routes, shared navigation.css/navigation.js), 1 typography cleanup across existing pages. 2 new specs: navigation.spec.md and typography.spec.md. 0 new downloaded assets; existing app icon reused.

## Reference extraction
Desktop reference: 1000px transparent bar at top, 56px tall, shrinks to717.633px white pill with50px radius and6 soft shadow layers. Wordmark collapses101px brand→48px icon container. Source variant already changes by scrollY33px. Mobile390px full bar→342px floating bar with menu and CTA; expanded menu has2columns. No source announcement cloned because our site has no announcement. Source uses Framer layout animation; duration not exposed as CSS.

## Implementation adaptation
1140px bar→900px pill to accommodate longer GO transit watch brand and links. Compact trigger24px, CSS360ms cubic-bezier(.22,1,.36,1). Fixedtop16px desktop/12px mobile. Original brand icon retained, wordmark fades/collapses while all desktop links remain. Responsive disclosure below1100px. Android waitlist is a desktop navigation option and a mobile menu option, with current-page indication. Disclosure supports Escape with focus restoration, outside click and link selection. Reduced motion supported.

## Verification
Cloudflare Pages Function bundle compiles. No npm build/TypeScript project exists for this plain static site; node --check passes for both navigation and waitlist JS. All5local routes return200 with exactly1shared header. Source/site screenshots compared at desktop/mobile; additional checks at768and320px. Native browser checks verify1140px initial nav and900px compact nav with wordmark0px; Android navigation works from mobile menu; Escape closes and restores toggle focus. Computed labels have normal letter spacing and no uppercase transform. Quoted Built for the everyday journey label removed. Literal/encoded em-dash and CSS spacing audit passes. Fixed decorative station-haze overflow identified at768px. Signup API/function behavior is unchanged.

Known differences: our brand, routes, green active state, and wider navbar are intentional adaptations. Framer dependency not introduced; CSS contraction uses chosen timing rather than copying an inaccessible spring configuration. Seasonal icon cycling is replaced by the navbar logo's direct home link.

Production deployed: https://1ce003d6.gotrainwatch-web.pages.dev; custom domain https://gotrainwatch.ca verified. Live navbar measured1140px at top and900px when scrolled; Android navigation and mobile disclosure verified. Live waitlist at768px has768px document width (no horizontal overflow).
