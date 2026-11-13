# Station detail verification

Published 71 static station pages on 2026-11-10. All 71 production URLs returned HTTP 200. The public station API returned seven daily history entries.

Local desktop (1440px), tablet (768px), and mobile (390px) checked. Mobile and tablet have no horizontal page overflow. Search returned correct Union and Unionville routes; production directory search returned Brampton with its dedicated URL. Real Apple Maps loaded; real historical observations and departure board loaded. Browser connection timed out during the final production link click, so a final production screenshot was not captured.

Backend TypeScript checking and 104 tests passed, including WeatherKit signature/expiry and input/attribution validation. Production weather endpoint returns generic 503 until WEATHERKIT_SERVICE_ID is configured; unknown stations return 404. No real WeatherKit response has been verified.

Backend deployed as dpl_ER8ainwbnFx3rnUXWfLtmTDJrS9T, preserving the previously deployed announcements release. Website deployment: https://c16d2008.gotrainwatch-web.pages.dev (production branch release/testflight-1.0).

## Readability and app palette update
Published larger typography throughout directory and details: 16px body copy, 14–15px supporting copy, 24px mobile station heading, and 44px navigation targets. Verified no page overflow at 320, 390, 768 and 1440px. Chart explanation now remains visible and chart bars have a defined height. Mobile departure platform details wrap below the route.

`brand.css` mirrors light ShellTheme asset colors: canvas #F2F4F7, ink #111114, secondary #6C6C70, green #3E8314, charcoal #231F20 and lime #B6DC79. GO line colors match Models.swift; badge text remains ink for contrast. Measured contrast: secondary/canvas 4.74:1, charcoal/lime 10.48:1, green/white 4.71:1. Published stylesheet and 16px copy confirmed in browser. Production screenshot: docs/design-references/station-readability-mobile.png. Website deployment: https://2c03461c.gotrainwatch-web.pages.dev.

## Gradient contents, icons, and live weather
November 10, 2026: scheduled platform text uses a clipped gradient and its Font Awesome icon uses an SVG linearGradient fill. Verified on the published page at 390px with no horizontal overflow. Locally hosted Font Awesome Free 7.3.1 SVG icons replace station UI icons, homepage controls/feature glyphs, and React FAQ controls; GO brand marks stay the app's own assets. Website TypeScript and production bundle build passed.

New WeatherKit key 5BF5CR4AQT returned current weather successfully after Apple-side configuration was corrected. Production /api/station-weather?code=BR returned 200; Maps and station API also returned 200. Backend TypeScript and 105 tests passed. Live weather and required Apple Weather branding/data-source link were observed on the published page. Screenshot files: docs/design-references/station-gradient-icons.png and station-live-weather.png.

Website deployment: https://ffc12968.gotrainwatch-web.pages.dev. No iOS changes retained; bus-gate audit is deferred in docs/next-app-release-todo.md.
