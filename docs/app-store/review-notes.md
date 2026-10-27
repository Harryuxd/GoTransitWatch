GO transit watch 1.1 (247) — App Review information

RESPONSE TO THE OCTOBER 16 REVIEW (1.0, BUILD 152)
5.1.1(iv), location permission: The custom location screen and its Not Now action have been removed from onboarding. Routes requests location directly through the native iOS prompt. Location is optional; if denied, users select stations manually. There is no custom screen encouraging permission before the system prompt.

3.1.1, In-App Purchase: Custom promo-code redemption and promo-code entitlements have been removed. Paid Pro access uses Apple's StoreKit In-App Purchase only: Pro Monthly, Pro Yearly and Pro Lifetime. TestFlight/sandbox receipt detection does not automatically grant Pro.

2.1(b), expired-preview testing: No registration or app sign-in is required, so there are no demo-account credentials. Leave Sign-in required unchecked. New installations receive a 30-day Pro preview managed per installation. It is not a StoreKit subscription trial and never charges automatically.

TO TEST THE EXPIRED-PREVIEW PURCHASE FLOW NOW
1. Open Search (rightmost tab), then the Settings gear. On the open Duo/iPad map layout, Settings is also available from the map gear.
2. Scroll to Subscriptions & payments.
3. Tap End free preview and confirm.
This applies the real expired-preview rules immediately and persists after relaunch. Existing verified purchases are unaffected; use a sandbox Apple Account without an active purchase.

After expiry, free riders retain full-day Routes and UP Express schedules and the GO network map, supported by ads. A dismissible Pro paywall appears on the next cold launch and when a Pro feature is tapped. To open it explicitly, use Settings > Subscriptions & payments > GO transit watch Pro, or a Pro feature such as My Trips or Union.
Select Monthly, Yearly or Lifetime and tap Continue to open Apple's StoreKit purchase sheet. Monthly and Yearly auto-renew; Lifetime is a one-time non-consumable. Prices come from StoreKit. Restore purchase is in Settings and restoration is also available on the paywall. Cancelling a purchase leaves free access available.

IPHONE DUO SUPPORT
Version 1.1 adapts to the closed outer display, open inner display and partial folds. Wide layouts show the map and trip information side by side; navigation and controls respect the available space and reserved regions. Compact Dynamic Island content adapts to Duo's narrow vertical presentation, including short countdowns and shared-platform numbers.
To inspect: open a route and trip details, then fold/unfold Duo. Track a trip departing within 3 hours, then return Home or lock the device to inspect its Live Activity. iPhone and iPad remain supported.

ADS, TRACKING AND PRIVACY
Only free-tier riders see AdMob native ads in departure lists and the trip-details footer. Pro and the 30-day preview are ad-free. Use End free preview to inspect ads; unfilled ad slots collapse. On a fresh install, unpaid riders receive Apple's ATT prompt after onboarding. Denial does not block features or ad loading. App Privacy disclosures have been updated for ads, tracking and analytics.

The app is distributed in Canada only; use the Canadian storefront for purchase testing. No physical transit ticket is sold through Pro. GO transit watch is independent of Metrolinx/GO Transit.
Privacy: https://gotransitwatch.ca/legal/privacy/
Terms: https://gotransitwatch.ca/legal/terms/
