# App Review Notes Draft

## Review notes

Go Transit-Tracker is a native SwiftUI transit companion for GO Transit riders.

- No account is required to use the app.
- Core Schedule, Map, Union, and Alerts features are available without purchase.
- GO Rider Pro includes two Apple StoreKit purchase options: a monthly auto-renewing subscription with a one-month introductory trial, and GO Rider Pro Lifetime as a non-consumable one-time purchase. Both unlock widgets, trip reminders, favorites, and ad removal.
- The free experience uses Google AdMob in a non-personalized configuration.
- Location is optional and is only requested after the user enables nearby station sorting or automatic departure-station suggestions.
- Calendar access is requested only when the user taps Add to Calendar for a trip.
- Notifications and Live Activities are requested only when the user creates trip reminders.
- The app uses the time-sensitive notification entitlement for imminent transit departure reminders.

## Reviewer walkthrough

1. Open Schedule to browse live departures and route results without signing in.
2. Open Map to browse the GO network map.
3. Open Union to view departures.
4. Open Settings to view Privacy Policy, Terms & Support, and the GO Rider Pro entry point.
5. Tap Subscribe to GO Rider Pro to review the paywall, restore purchases, and subscription terms.
6. Long press or use the trip reminder flow from Schedule/Union to test reminder and Live Activity permissions.
