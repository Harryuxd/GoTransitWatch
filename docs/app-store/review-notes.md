# App Review Notes Draft

## Review notes

Go train watch is a native SwiftUI transit companion for GO Transit riders.

- No account is required to use the app.
- Core Schedule, Map, Union, and Alerts features are available without purchase.
- New installs receive full GO Rider Pro access for the first 30 days automatically (app-side grace period, not a StoreKit introductory offer).
- After the grace period, GO Rider Pro includes two Apple StoreKit purchase options: GO Rider Pro Yearly (auto-renewing subscription) and GO Rider Pro Lifetime (non-consumable one-time purchase). Both unlock widgets, platform numbers, trip reminders, and train tracking.
- Free users can browse schedules, plan trips, use the map, and save favorite routes without purchase.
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
6. Open **Tracked** for starred / tracked trains (GO Rider Pro for reminder/Live Activity flows).
7. Open **Settings** to view Privacy Policy, Terms & Support, and the GO Rider Pro entry point.
8. Tap Subscribe to GO Rider Pro to review the paywall, restore purchases, and subscription terms.
9. Use the trip reminder / track flow from Trips or trip detail to test reminder and Live Activity permissions.
