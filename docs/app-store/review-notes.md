# App Review Notes Draft

## Review notes

GO transit watch is a native SwiftUI transit companion for GO Transit riders.

- No account is required to use the app.
- Core Schedule, Map, Union, and Alerts features are available without purchase.
- New installs receive full GO transit watch Pro access for the first 30 days automatically (app-side grace period, not a StoreKit introductory offer). During these 30 days every feature is unlocked and no feature paywalls appear.
- After the grace period, GO transit watch Pro includes Apple StoreKit purchase options: GO transit watch Pro Yearly and GO transit watch Pro Monthly (auto-renewing subscriptions) and GO transit watch Pro Lifetime (non-consumable one-time purchase). All options unlock the full experience: full-day schedules, trip planning / search, Union departures, saving trips to My Trips, the service-date picker, auto-select nearest station, platform numbers, Home Screen widgets, trip reminders + Live Activities, train tracking, and custom app icons.
- Free users (after the grace period) can still see the **next 2 departures** on a corridor and the GO network map without purchase. The rest of the day's schedule and the Pro features above show a full-screen GO transit watch Pro page (with a Free vs Pro comparison table) which can always be dismissed with a visible close (X) button.
- **Auto-presented paywall:** once the free grace period has ended and the user has not subscribed, the full-screen GO transit watch Pro page is presented automatically on the first cold launch. It always has a visible close (X) button; dismissing it returns to the free app (next-2-departures + map). A reviewer testing a non-subscribed account past the grace window will see this page on launch and when tapping a Pro feature — this is expected behavior, and every paywall is dismissible.
- Note for review: the comparison table lists an "Ad-free experience (coming soon)" row. The app does **not** currently serve ads or include any ad SDK; this row describes a planned future benefit only.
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
8. Tap the GO transit watch Pro entry (or "Continue" on the full-screen paywall) to review the Free vs Pro comparison table, the Monthly / Yearly / Lifetime options, restore purchases, and subscription terms.
9. Use the trip reminder / track flow from Trips or trip detail to test reminder and Live Activity permissions.
10. If testing a non-subscribed account past the 30-day grace window, the full-screen subscribe page appears automatically on launch; tap the X to dismiss and continue using the free app (next 2 departures + map).
