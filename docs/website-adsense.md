# Website advertising

The website uses **Google AdSense**; the iOS app continues to use AdMob.
The existing `site/web/app-ads.txt` only authorizes app advertising and does not
activate website ads. The owner confirmed that AdSense uses the same publisher
ID: `ca-pub-8904155467163897`. It was removed from the root `wrangler.toml` on
November 23, 2026, so the site carries no AdSense tag or `ads.txt`. Set it there again to
start site review, with `ADSENSE_AUTO_ADS_ENABLED=false` until approval and consent setup.

## Connect the site

1. In [AdSense](https://www.google.com/adsense/), add `gotransitwatch.ca` under Sites.
2. Copy the account's publisher ID (`ca-pub-` followed by 16 digits).
3. Confirm `ADSENSE_PUBLISHER_ID` in the root `wrangler.toml` matches the account.
   Keep `ADSENSE_AUTO_ADS_ENABLED` set to `"false"` initially.
4. Deploy from the repository root so Pages includes `functions/_middleware.js`:
   `npx wrangler pages deploy site/web --project-name gotrainwatch-web`.
5. Check the homepage's response HTML for `google-adsense-account` and open
   `https://gotransitwatch.ca/ads.txt`. It must contain the AdSense publisher ID.
   Select the meta-tag verification option in AdSense and request site review.

The middleware generates `/ads.txt` from the configured account. It leaves the
app's separate `/app-ads.txt` unchanged. With no valid publisher ID, no website ad
code or account metadata is added. Preview deployments stay ad-free unless their
environment is explicitly configured too.

## Enable ads after approval

1. Wait until AdSense reports the site as Ready.
2. Configure and publish applicable consent messages in AdSense **Privacy & messaging**,
   including Google's certified European regulations message for EEA, UK and Swiss
   visitors. Use the Google-provided privacy-choice controls for those messages.
3. Enable Auto ads in AdSense. Preview desktop and mobile placements; exclude legal,
   Android waitlist and `/trip` pages in the dashboard as well. Start with in-page
   placements and turn off anchor and vignette formats to keep transit information
   easy to use. Review station maps and departure boards for obstructive placements.
4. Set `ADSENSE_AUTO_ADS_ENABLED` to `"true"` in `wrangler.toml` and redeploy.
   Use `[env.preview.vars]` overrides with the flag set to `"false"` if you deploy
   preview branches after activating production ads.
5. Check `/`, `/stations/` and a station detail page for a single async AdSense
   script. Confirm the consent message and browser console in a deployed preview
   before enabling the production setting. Do not click your own ads.

The middleware adds verification metadata to the homepage and station HTML and
loads Auto ads only when explicitly enabled. Every existing script receives a
fresh response nonce, and a strict CSP permits trusted scripts to load their
dependencies. Other security directives remain in place. Transformed HTML uses
`Cache-Control: no-store` so nonce-bearing responses are not reused.

Static-only local servers do not execute Pages Functions. For local integration
checks, use `workers/trip-og/node_modules/.bin/wrangler pages dev site/web --port 8788`
with the settings in the ignored root `.dev.vars` file. For an ad-free rollback,
set `ADSENSE_AUTO_ADS_ENABLED` to `"false"` and redeploy; verification and seller information
remain available for the configured account.

References: [Connect your site](https://support.google.com/adsense/answer/7584263),
[AdSense CSP integration](https://support.google.com/adsense/answer/16283098),
[Google consent requirements](https://support.google.com/adsense/answer/13554116).
