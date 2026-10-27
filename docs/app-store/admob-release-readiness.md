# AdMob and App Store readiness — 27 October 2026

## Verified

- Release 1.1 build 246's actual archived Info.plist contains the production AdMob iOS app ID and native ad unit. Both match the signed-in AdMob account's iOS app and **Departures native** unit. No IDs were changed or exposed in this document.
- Debug intentionally uses Google's test native unit. Release uses the configured production unit; the source does not set test-device identifiers or force all requests into test mode.
- The shared scheme now runs `scripts/validate-admob-release.py` after archiving. It rejects missing/test app IDs or native IDs, mismatched publishers, and missing ATT text before attempting placeholder symbol repair. Inspect the archive post-action log if it fails; Xcode post-action errors may not fail the archive itself.
- GoogleMobileAds and UserMessagingPlatform placeholders receive UUID-matched bundles only after the script confirms they contain no executable code. Actual vendor libraries cannot use this fallback.
- The Google AdMob **account is approved**. The **iOS app still Requires review** and its App Store details are blank. Account approval does not complete app readiness.
- `https://gotransitwatch.ca/app-ads.txt` is public and its DIRECT publisher entry matches the production app/unit publisher.
- Marketing domain is `https://gotransitwatch.ca`. Website canonical metadata, social metadata, sitemap and robots now use that domain. The old domain remains a compatibility alias, not the primary URL.
- The user approved publishing corrected App Privacy answers in this task. All 11 types are now configured and published; Device ID is disclosed for tracking. The privacy and privacy-choices URLs are `https://gotransitwatch.ca/legal/privacy/` (Apple says URL changes take effect with the next app version).
- `app-privacy-questionnaire.md` contains the published matrix. The app privacy manifest has the same rows and keeps its required-reason API declarations. The Release device build passed after the change.

## Release still needed

Build 247 includes the changed privacy manifest, production ad IDs, all 11 privacy rows, valid signatures and matching dSYMs. Archive: `~/Library/Developer/Xcode/Archives/2026-10-27/GO transit watch 1.1 (247).xcarchive`. The uploaded binary is **Validated**, with **Includes Symbols: Yes**. App Store version **1.1 — Prepare for Submission** now has build **247** selected. Updated Review Notes address the previous location prompt, promo entitlement and expired-preview feedback, and describe iPhone Duo testing. TestFlight What to Test notes are saved. The subscription group, Monthly, Annual and Lifetime products are staged together in one draft submission (4 items). The app version must be added to that same draft after screenshots are finished. Screenshots and final review submission remain pending. Build 247 has no TestFlight groups assigned yet; testing notes are saved, but tester distribution remains pending.

When the app is publicly available, link its Apple App Store listing to the existing **GO transit watch — iOS** app in AdMob, complete app-ads.txt verification if requested, and let Google finish app readiness review. Apple's approval alone does not guarantee full ad serving.

Ads are shown only after the 30-day Pro preview ends and only to free-tier riders. Pro riders never load the ad SDK. The active placements are departure lists and the trip-details footer; the separately created Map native unit is not used by this app version. This task did not turn on ads for Pro/preview riders.

## Context and sources

- Claude recall: `7b3gxkf #1387` (unfinished App Privacy audit), `3zrrxwn #541–546` (user's domain correction).
- [Google app readiness](https://support.google.com/admob/answer/10564477)
- [Google app-ads.txt verification](https://support.google.com/admob/answer/14538460)
- [Google data disclosure](https://developers.google.com/admob/ios/privacy/data-disclosure)
- [Apple App Privacy details](https://developer.apple.com/app-store/app-privacy-details/)
