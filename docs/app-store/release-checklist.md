# App Store Release Checklist

- Confirm App Store Connect products: Monthly (`go_transit_rider_pro_monthly` $1.99), Yearly (`go_train_watch_pro_yearly` $19.99), and Lifetime (`go_train_watch_pro_lifetime` $59.99) are created, priced, approved, and attached to the app version.
- Verify the shipped build contains the location usage description and updated paywall disclosure.
- Publish Framer → `gotrainwatch.ca`; upload AASA from `site/framer/` (see `docs/gotrainwatch-hosting.md`); App Store Connect → `/legal/privacy` and `/legal/terms`.
- Verify Privacy Policy and Terms & Support are visible in Settings and from the paywall.
- Verify the free experience works without login or purchase.
- Verify reminder, notification, calendar, widget, and Live Activity flows on a fresh install.
- Verify the archive contains no advertising SDKs and App Privacy answers match the shipped build.
- Paste the review notes from `docs/app-store/review-notes.md` into App Review Information.
- Paste the store copy from `docs/app-store/app-store-connect-copy.md` into App Store Connect.
- Complete App Privacy answers using `docs/app-store/app-privacy-questionnaire.md`.
- Apple Watch: follow `docs/app-store/watch-app.md` (register watch bundle IDs + App Group, test sync and the complication on a real watch, add watch screenshots).
