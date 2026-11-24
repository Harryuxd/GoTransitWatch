# App Privacy questionnaire — version 1.3

Updated 23 November 2026 (readable session replay with searches hidden, 1.3; Photos added) and 27 October 2026 against the app code, the installed Google Mobile Ads 12.14.0 privacy manifest, and Google's data disclosure guidance.

## App Store Connect answers

Data collection: **Yes**. Tracking: **Yes** (AdMob Device ID, with ATT permission).
The answers cover both the app and its third-party SDKs, including optional analytics. No account is required, but data linked to a device can still be linked to the user under Apple's definition.

| Data type | Purposes | Linked to user/device | Used for tracking |
|---|---|---|---|
| Precise Location | App Functionality | No | No |
| Coarse Location | Third-Party Advertising, Analytics | Yes | No |
| Purchase History | App Functionality, Analytics | Yes | No |
| Device ID | App Functionality, Analytics, Third-Party Advertising | Yes | Yes |
| Product Interaction | Analytics, Third-Party Advertising | Yes | No |
| Advertising Data | Analytics, Third-Party Advertising | Yes | No |
| Other Usage Data | Analytics | Yes | No |
| Photos or Videos | App Functionality | No | No |
| Crash Data | Analytics | No | No |
| Performance Data | Analytics, Third-Party Advertising | No | No |
| Other Diagnostic Data | App Functionality, Analytics, Third-Party Advertising | No | No |
| Other User Content | App Functionality | No | No |

The AdMob-linked flags and tracking flags above follow the installed SDK manifest: Device ID is marked tracking; Coarse Location, Product Interaction and Advertising Data are marked linked but not tracking. This corrects earlier Claude notes that treated all anonymous/device-associated data as unlinked and marked all ad data tracking. Reassess these answers if SDK versions, mediation, data sharing or ad campaigns change. The app does not currently run developer advertising campaigns.

Keep `NSPrivacyTracking` false with no tracking domains in the app's `PrivacyInfo.xcprivacy`: setting it true without domains fails upload (ITMS-91064). Device ID tracking is still declared per type.

## Collection in this app

- AdMob: IP-derived approximate location, device identifiers, ad views/interactions, crash and performance diagnostics. The app requests ATT for unpaid riders; denial does not block features or ad loading.
- PostHog: random installation ID, named events, screens, line/bus route codes and session replay with readable app text (searches, text fields, attached photos, ads, trip map and distance masked; sampled) associated with that installation (declared linked to device). Analytics is on by default and can be disabled in Settings. GeoIP, console/network replay capture and automatic error collection are disabled. Purchase/plan events include StoreKit product choice and outcomes.
- Search History: not collected by analytics. Searches, recent searches and the Search map are masked in replays, and search events carry steps only (no stations, lines or text).
- Photos or Videos: optional screenshots attached to Report Data Issue.
- StoreKit: purchase/subscription status to unlock Pro. Keep Purchase History linked, consistent with the existing published answer and installation-associated purchase analytics.
- Optional location: nearby stations and optional automatic origin selection; manual selection remains available.
- Firebase: anonymous identifier for the Feature Requests board. No user account is required.
- Notifications: push tokens and installation IDs are sent to our own server for saved-trip Live Activities and opted-in service alerts.
- Report Data Issue: user-submitted notes, app diagnostics, app/iOS version, device model and a trip snapshot. These are App Functionality, not advertising or tracking.
- Favourites, saved routes and reminders otherwise remain on device/App Group storage.

## Publishing checklist

1. App Store Connect → GO transit watch → App Privacy → Data Types → Edit: select all 12 data types in the table.
2. Complete each type's purposes, linked flag and tracking flag using the table. Do not answer No to tracking globally.
3. Privacy Policy URL: **https://gotransitwatch.ca/legal/privacy/**.
4. The optional User Privacy Choices URL may use that same privacy page, which explains the in-app analytics control and iOS tracking controls; it must not point to Terms.
5. Inspect Product Page Preview, then publish the completed answers when approved.
6. Archive a new build containing the updated app privacy manifest. Do not patch the signed app inside an existing archive.

Marketing URL: **https://gotransitwatch.ca** (the user's confirmed domain).
Terms URL: **https://gotransitwatch.ca/legal/terms/**.

The bundled app manifest now declares tracking and the merged app/AdMob rows. Google also ships its own SDK privacy manifest; keep it in the archive. Existing UserDefaults and file-timestamp required-reason declarations are preserved. Do not invent tracking domains: the SDK handles its networking and ATT restrictions.

## Sources

- [Apple App Privacy Details](https://developer.apple.com/app-store/app-privacy-details/)
- [Google Mobile Ads data disclosure](https://developers.google.com/admob/ios/privacy/data-disclosure)
- Installed SDK: `GoogleMobileAds.framework/PrivacyInfo.xcprivacy` (12.14.0).
- Recall context: `7b3gxkf #1387` (unfinished live privacy audit), `3zrrxwn #541–546` (correct marketing domain).
