# Trip sharing

The iOS trip-details Share controls send a versioned HTTPS URL and a plain-text summary. A local SwiftUI image supplies share-sheet preview metadata. The public URL serves HTML with Open Graph metadata and a 1200 × 630 PNG so Messages and other clients can generate a rich link preview without running JavaScript.

## Routes

- `/trip?v=1&from=UN&to=OA&depart=1790025300&arrive=1790027820&mode=train&trip=1234&line=LW`: recipient page.
- `/trip/preview-v2.png` with the same query (the original image route remains supported): cacheable PNG containing shared trip information, never a live status or platform.
- `/trip/status` with the same query: fresh GO departure check; fails to an explicit unavailable state.
- `/.well-known/apple-app-site-association`: associates `/trip` with `JCYY9VGSY4.com.harryuxd.gotransittracker`.

Times are Unix seconds and displayed in America/Toronto, including the date on overnight arrivals. The payload contains route/service details only; no identity, GPS, tracking session, reminder, or platform. These are public, shareable URLs, not private or authenticated records. Pages opt out of search indexing.

Station names in `lib/stations.json` are generated from the bundled GOStations.swift list. Known station codes override sender-provided names. Bus stops outside that list use bounded, HTML-escaped names. Regenerate the directory when the bundled station list changes.

## Development

Run `npm ci`, `npm test`, and `npm run dev` in `legal-site`. The local server is at http://127.0.0.1:4173 and uses the same handlers as Vercel. Set `PORT` to choose a different port.

The live check uses `METROLINX_API_KEY` if configured, with the same existing public-key fallback used by the Live Activity server. It has a four-second timeout. It matches trip number, local date, line, and scheduled departure time; ambiguous or missing matches never become “on time.” Pages refresh once per minute while visible and expose manual refresh. Arrival estimates and train GPS are not currently served on the web page. Old trips show that their shared arrival time has passed and offer route planning. Cached social previews remain a static snapshot; the page is the source of fresh departure information.

## Release order

1. Deploy this directory to the existing `legal-site` Vercel project, whose production host is `legal-site-azure.vercel.app`. This branch does not deploy production automatically.
2. Check the page, PNG, status response, and association file on that host. The association file must return JSON directly with HTTP 200 and no redirect. Preview deployments with deployment protection cannot be fetched by messaging crawlers.
3. Enable Associated Domains for the app's Apple App ID if it is not already enabled, and refresh its signing profile. The entitlement is included in this branch.
4. Install a newly signed app build, then tap the HTTPS link from Messages on a real iPhone. Confirm cold and warm launches open the correct trip; tracking and reminders require the recipient's own actions. Also check Messages and WhatsApp preview generation and browser fallback on a device without the app.
5. Release the app after the public routes work. If moving to a branded domain later, update `TripShareLink.host`, the entitlement, and `origin` in `lib/trip-share.mjs` together; retain the old domain's links.

There is no verified App Store listing URL in the repository, so the recipient page offers the existing app link, GO's planner, and the product website instead of inventing a download destination.

## Checks

`npm test` covers server-rendered metadata, PNG dimensions, invalid/duplicate input, HTML escaping, old and overnight trips, live service matching, cancellations, missing estimates, nested feed formats, and upstream failures. `TripShareLinkTests` covers app URL generation/decoding, service mode, unknown initial status, malformed input, and compatibility with existing widget links. Browser inspection covers narrow mobile layout, light/dark appearance, console errors, and overflow. Public association and third-party crawler behavior require deployment and real-device verification.

Native UX review: provisional 8/10. The feature reuses the system share sheet and existing navigation, gives the share action an accessible label, and adds clear invalid-link recovery. Verify the share flow with VoiceOver and the largest Dynamic Type sizes on a physical device before treating it as 10/10.

The native and web previews follow the Lock Screen Live Activity composition: WidgetInk `#231F20`, WidgetLime `#B6DC79`, a centered white GO brand mark, opposing station-code/clock columns, a dotted route, and a flush lime footer. The footer says “Shared trip” rather than showing a frozen live status. The web image uses bundled Inter fonts; the native image uses system fonts. The new image URL lets preview clients fetch the revised design without reusing the original PNG cache.
