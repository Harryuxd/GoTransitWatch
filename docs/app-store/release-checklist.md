# App Store Release Checklist

- Confirm App Store Connect products: Monthly (`go_transit_rider_pro_monthly` $1.99), Yearly (`go_train_watch_pro_yearly` $19.99), and Lifetime (`go_train_watch_pro_lifetime` $59.99) are created, priced, approved, and attached to the app version.
- Verify the shipped build contains the location usage description and updated paywall disclosure.
- Publish the existing Cloudflare Pages site from `site/web` → `gotransitwatch.ca`, including its `.well-known/apple-app-site-association`. App Store Connect privacy URL → `https://gotransitwatch.ca/legal/privacy/`.
- Verify Privacy Policy and Terms & Support are visible in Settings and from the paywall.
- Verify the free experience works without login or purchase.
- Verify reminder, notification, calendar, widget, and Live Activity flows on a fresh install.
- Verify App Privacy answers match the shipped build, including the AdMob rows in `app-privacy-questionnaire.md` (tracking: Yes).
- Verify the public privacy policy, FAQ and homepage describe AdMob accurately.
- Real AdMob IDs set in `Config/LocalSecrets.xcconfig` for the archive (app ID and shared native unit). The current app uses departure-list and trip-footer placements; the separate map unit is unused.
- Run `scripts/validate-admob-release.py` against the completed archive; confirm its dSYMs include matching Google placeholder UUIDs.
- After App Store publication, link the public listing in AdMob and finish app verification/readiness review. Account approval alone does not establish app readiness.
- Paste the review notes from `docs/app-store/review-notes.md` into App Review Information.
- Paste the store copy from `docs/app-store/app-store-connect-copy.md` into App Store Connect.
- Complete App Privacy answers using `docs/app-store/app-privacy-questionnaire.md`.
