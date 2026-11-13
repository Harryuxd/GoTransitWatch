# Completion and QA

## Output

- Source: https://flighty.com/airports → https://gotransitwatch.ca/stations/ .
- Existing static website retained, as explicitly requested. Homepage desktop/mobile navigation gained a Live stations link; existing marketing, legal, Android waitlist and shared-trip routes preserved.
- Six sections: header/search, geographic map, station directory/table, station details dialog, methodology, footer.
- Two JS component modules and two corresponding saved specifications: StationMap and StationDashboard.
- No Flighty assets downloaded into the product. Existing GO transit watch logo reused; source screenshots and measured computed styles retained only as design references. Original GO SVG geometry and system/Inter fonts replace source Apple MapKit and proprietary font.

## Checks

- Existing `npm --prefix site/ui run build`: passed. Static HTML/CSS/JS page has no additional framework build step.
- Backend TypeScript check and all90tests passed, including11new observation/departure/cache tests. Existing ActivityKit fixture validation passed.
- New JS modules and catalog export script pass node --check; git diff --check passed.
- Desktop1440,tablet768,mobile390 inspected. No page horizontal overflow at768or390; wide table scroll is contained.
- Search Brampton→one row, line filter Kitchener→14stations, live/7days toggle, dialog open/close, scheduled/expected departure/platform presentation verified.
- Error/catalog fallback and stale-data neutral rendering inspected before API publication; no fabricated statistics.
- Runtime check caught and corrected Node24 JSON import-attribute issue, redeployed and verified HTTP200.
- Natural minute cron collected public feed successfully; existing trip1239and3539pushes also succeeded in same deployment.
- Public GET serves71stations, source timestamp and collection start; fresh station observations appeared and persisted in7dayview.
- Live Brampton departure panel rendered trip3539scheduled12:19AM/expected12:20AM, scheduled platform2, with no confirmed assignment claim.
- Published website HTTP200 and verified in Chrome; console error/warning check empty.

## Deployment

Backend production deployment: dpl_HQA1XSwahutDn5n5uCMdZWvor6e8, https://go-tracker-live-activity.vercel.app .
Cloudflare Pages production branch is release/testflight-1.0, not main. Initial main upload was a preview; final website deployed using the configured production branch. Canonical public route verified.

## Known limits

- History starts at first deployment; initially sparse. Seven-day summaries are rolling observations, not official on-time statistics or a complete trip census.
- A train must be reported stopped at a passenger station within a fresh source snapshot to contribute. Samples can miss short stops; moving-train trip delay is not attributed to unvisited stations.
- Each unique observed station/trip/service-day contributes its highest sampled delay; averages includezero-delay trips. Report threshold3min.
- Notices can include planned works and near-duplicate official advisories; station-specific notices match their station and line-wide notices match lines.
- Source clone intentionally customized for GO geography/branding; no TVmodeorAppleMapKit reproduction. Source full-page screenshot encoding failed, so saved desktop/tablet/mobile viewport references were used.
- Rider reports and private diagnostics are not included; a community reporting feature is a separate future layer with clear counting and disclosure.
