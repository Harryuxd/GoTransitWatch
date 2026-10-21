GO transit watch: review information for this build

No user registration or sign-in is required. There are no login credentials to provide. Please leave Sign-in required unchecked.

FREE PREVIEW AND EXPIRED-PREVIEW TESTING
New installations receive 30 days of Pro preview access. This is an app-managed preview per installation, not a StoreKit subscription trial. It does not charge automatically.

To test the expired-preview purchase flow immediately:
1. Open My Trips, UP Express or Search, then tap the Settings gear.
2. Scroll to Subscriptions & payments.
3. Tap End free preview and confirm End free preview.
4. The installation now uses the same access rules as an expired preview. This persists after relaunch. Existing verified StoreKit purchases are unaffected; use a sandbox Apple Account without an active purchase to test the free tier.

AFTER THE PREVIEW ENDS
Free access includes the next two departures on a corridor and the GO network map. The paywall appears on the first cold launch after the preview has ended and can be closed with the X button. Pro-only actions also open this dismissible paywall: My Trips, Union, a locked feature, Get Pro, or Settings > Subscriptions & payments > GO transit watch Pro.

Choose Pro Monthly, Pro Yearly, or Pro Lifetime and tap Continue. Apple's StoreKit confirmation sheet completes the purchase. Verified purchases unlock Pro, and Restore purchases restores existing purchases. Monthly and yearly products auto-renew; Lifetime is a one-time non-consumable purchase. Prices are fetched from StoreKit. Cancelling leaves the app on the free tier.

The app is distributed in Canada only; please use the Canadian storefront when testing product availability.

CHANGES ADDRESSING THE OCTOBER 16 REJECTION
5.1.1(iv): Onboarding no longer shows a custom location pre-permission screen; the Routes tab triggers the native iOS location permission prompt directly. Users can deny it and choose stations manually.
3.1.1: Custom promo-code redemption and custom promo entitlements were removed. Paid access uses StoreKit only. Automatic Pro access based on TestFlight/sandbox receipt detection was also removed.
2.1(b): The End free preview action above lets you inspect expired-preview behavior immediately without a login or waiting 30 days.

NEW IN THIS BUILD
Live Activities: Adding a trip to My Trips shows a Lock Screen and Dynamic Island Live Activity when the train departs within 3 hours. For trips further out, the Live Activity starts automatically 3 hours before departure through an ActivityKit push, even if the app is closed, with a short alert that the trip is coming up. Users can pause it from the trip's menu or remove the trip. Service-alert notifications for saved trips are sent regardless of departure time.
Transit Wrapped: My Trips > Past > Transit Wrapped shows a personal recap of completed rides (top lines, trips, stations, milestones). It is built only from rides stored on the device and can be shared as an image. On a fresh install it shows an empty state until trips are completed.

CURRENT NAVIGATION
Routes: corridor departures and schedule.
My Trips: saved trips, Past trips and Transit Wrapped (Pro after preview); Settings gear.
Union: Union departures (Pro after preview).
UP Express: UP Express departures; Settings gear.
Search: journey planning (Pro after preview); Settings gear.

Location is optional. Manual station selection remains available after denial. Physical transit tickets are separate from digital Pro access.
