# App Review Notes Draft

## Review notes

GO transit watch is a native SwiftUI transit companion for GO Transit riders.

- No account is required to use the app.
- Core Schedule, Map, Union, and Alerts features are available without purchase.
- New installs receive full GO transit watch Pro access for the first 30 days automatically (app-side grace period, not a StoreKit introductory offer).
- After the grace period, GO transit watch Pro includes Apple StoreKit purchase options: GO transit watch Pro Yearly and GO transit watch Pro Monthly (auto-renewing subscriptions) and GO transit watch Pro Lifetime (non-consumable one-time purchase). All unlock widgets, platform numbers, trip reminders, and train tracking.
- Free users can browse schedules, plan trips, use the map, and save favorite routes without purchase.
- **Auto-presented paywall:** once the free grace period has ended and the user has not subscribed, a GO transit watch Pro sheet (with a Free vs Pro comparison table) is presented automatically on each cold launch. It always has a visible close (X) button in the top-left; dismissing it returns to the fully usable free app. A reviewer testing a non-subscribed account past the grace window will see this sheet on launch — this is expected behavior, not a hard gate.
- The app does not include an advertising SDK in this build.
- Location is optional during onboarding and in Settings. Without location, users pick stations manually.
- Calendar write-only access is requested only when the user taps Add to Calendar for a trip.
- Notifications and Live Activities are requested only when the user creates trip reminders.
- The app uses the time-sensitive notification entitlement for imminent transit departure reminders.

## Reviewer walkthrough

1. Open **Trips** to browse live departures and route results without signing in.
2. Open the Union board from the Trips hub card (sheet) to view Union departures.
3. Open **Plan** for From → To journey planning (including GO bus when enabled).
4. Open **UP** for UP Express departures.
5. Open **Map** to browse the GO network map.
6. Open **Tracked** for starred / tracked trains (GO transit watch Pro for reminder/Live Activity flows).
7. Open **Settings** to view Privacy Policy, Terms & Support, and the GO transit watch Pro entry point.
8. Tap Subscribe to GO transit watch Pro to review the paywall, the Free vs Pro comparison table, the Monthly / Yearly / Lifetime options, restore purchases, and subscription terms.
9. Use the trip reminder / track flow from Trips or trip detail to test reminder and Live Activity permissions.
10. If testing a non-subscribed account past the 30-day grace window, the subscribe sheet appears automatically on launch; tap the X in the top-left to dismiss and continue using the free app.
