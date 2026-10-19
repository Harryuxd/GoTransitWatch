# Apple Watch app

Companion watchOS app shipped inside the iOS app. Built October 2026.

## Targets and identifiers

| Target | Bundle ID | Notes |
|---|---|---|
| `GO Transit Watch Watch App` | `com.harryuxd.gotransittracker.watchkitapp` | Embedded in the iOS app (`Embed Watch Content`). Display name **GO Transit Watch**. watchOS 11.0+. |
| `GoTransitWatchWidgets` | `com.harryuxd.gotransittracker.watchkitapp.widgets` | Complications (circular, corner, rectangular, inline). Embedded in the watch app. |

- Signing team `JCYY9VGSY4`, automatic signing. Build number and marketing version track the iOS app (`scripts/bump-ios-build-number.sh` rewrites every `CURRENT_PROJECT_VERSION`).
- Both watch targets use `Config/GoTransitWatch.entitlements` (App Group `group.com.harryuxd.gotransittracker`). The watch app and its complication share that group **on the watch**; the iPhone's container is separate, so data moves over WatchConnectivity.
- Before the first archive, register both new bundle IDs and add the App Group to them in the Apple Developer portal (automatic signing normally does this the first time you build to a device).

## What it does

- **Routes + next departures:** opens on the last route used on the iPhone (falls back to Union ↔ Kitchener). Live times come straight from Metrolinx Open Data, so the watch works with the phone away.
- **My Trips:** saved trips synced from the iPhone.
- **Complication:** next train on the last-used route, advances per departure without a network call, refreshes every 15 minutes.
- **Pro:** mirrors the iPhone. Free riders see the next two trains; the complication is Pro (same as the iOS widgets). Pro state is the `WidgetEntitlementSnapshot` the phone syncs.
- **Offline:** if a refresh fails, the last good trains stay on screen with an "Offline" note; the last result per route is kept in memory only (not across app launches).

## Sync (iPhone → watch)

`Shared/WatchSyncPayload.swift` is compiled into both apps. `Support/Watch/WatchSyncManager.swift` (iOS) sends it with `WCSession.updateApplicationContext` after saved trips, favourites, recents, last route, time format or entitlements change (600 ms debounce) and when the app becomes active. `WatchSessionStore` (watch) stores the latest payload and mirrors time format, last route and the Pro snapshot into the app-group defaults the shared loader reads.

## Known gaps / not in v1

- **Not yet verified end to end on paired devices.** Simulator pairing hung; unit tests cover the payload only (`WatchSyncPayloadTests`). Test on a real iPhone + Watch before submitting.
- No in-trip tracking, service alerts, or watch-side station picker. Routes come from the iPhone.
- Live Activities already appear in the Smart Stack via `.supplementalActivityFamilies([.small])` (`TripReminderLiveActivity.swift`); that layout has not been tuned for the watch.
- No deep link from the watch into a specific trip on the iPhone.

## App Store Connect checklist for the watch

- Add Apple Watch screenshots to the version (Series 11 / 46 mm and Ultra 3 / 49 mm sizes). Capture from the watch simulator with `xcrun simctl io <watch-udid> screenshot`.
- App Privacy: the watch app adds no new data types. It calls Metrolinx Open Data directly with the same API key as the iPhone and stores only routes, trips and Pro state locally. It does not link PostHog, Firebase or Lottie.
- Description: mention Apple Watch next-train glance and complications (`app-store-connect-copy.md`).
- Test on device: fresh install pairing, sync after saving a trip, Pro on/off, airplane-mode iPhone with watch on Wi-Fi/LTE, complication on a face (rectangular, circular, corner, inline), Always On dimming.
