# GO transit watch: checks before uploading

Display name: **GO transit watch**
App bundle ID: `com.harryuxd.gotransittracker`
Widget bundle ID: `com.harryuxd.gotransittracker.GoTransitTrackerWidgets`
Watch app bundle ID: `com.harryuxd.gotransittracker.watchkitapp` (complications: `.watchkitapp.widgets`), see `watch-app.md`
Signing team: `JCYY9VGSY4`
App Store Connect Apple ID: **6761866826**

## Original record retained on October 6, 2026

The original App Store Connect record was renamed to **GO transit watch**, and its existing description was updated to match. Its bundle ID, SKU, prior TestFlight builds, and existing purchases remain on the original record. The unused new record, Apple ID 6819856517, was moved to Apple's Removed Apps list. No version was submitted for review.

The local project uses the original bundle ID in Debug and Release, including the widget, test targets, background task identifier, logging, and release automation. Display names remain **GO transit watch**. The app generates `gotransitwatch://` links and accepts `gotransittracker://` links.

## Services and signing

- **Firebase:** Restored the original `GoogleService-Info.plist` for `com.harryuxd.gotransittracker` in the existing `go-transit-watch` Firebase project. Keep the original Firebase app registration. The extra Firebase registration has not been deleted.
- **Push server:** Restored Vercel production `APNS_BUNDLE_ID` to `com.harryuxd.gotransittracker` and redeployed the server. The app uses `https://go-tracker-live-activity.vercel.app`. Fly was not modified because its trial has ended.
- **Website:** Cloudflare Pages and the trip-preview Worker retain the new branding and deployed trip routing fixes. The universal-link file includes the original app ID and the unused new ID for compatibility; the original app is supported.
- **Apple signing:** Use the original app and widget IDs, both with the existing App Group `group.com.harryuxd.gotransittracker`. Xcode may need to refresh provisioning profiles. Unsigned compilation does not validate distribution signing.

## Identifiers retained deliberately

The App Group, purchase lookup IDs, domain `gotrainwatch.ca`, server URLs, Xcode project and scheme names, Swift module/type names, source paths, and internal cache keys are retained. These identifiers need not match the app's display name.

The original record's lifetime product `go_transit_rider_pro_lifetime` is supported by the app's existing fallback list. Local StoreKit files do not change App Store Connect purchase metadata.

## Before your signed archive

Build and run the restored original-ID app on your phone, then test notifications, Live Activities, Firebase, and a shared trip link. Archive using Xcode and upload to the original record, Apple ID 6761866826. Choose that processed build for the version before submitting it for review.

The previous seven TripShareLinkTests and push-server checks passed. Plist validation and Git whitespace checks passed after restoring the original IDs. A fresh unsigned Release archive succeeded; packaged app/widget names, original bundle IDs, app icon, and original Firebase configuration were verified. Distribution signing and on-device service behavior still require your signed archive and device checks.
