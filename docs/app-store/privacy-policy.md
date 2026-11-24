# GO transit watch Privacy Policy

Last updated: November 2026

GO transit watch is a transit companion app for GO train and GO bus schedules, Find Route planning, Union and UP Express departures, the GO network map, trip sharing, Live Activities, and widgets — on iPhone, iPad, and CarPlay. No account is required to use the app.

Public web copy: https://gotransitwatch.ca/legal/privacy (source of truth: in-app `LegalDocument` copy in `Go Transit-Tracker/Support/LegalDocuments.swift`).

## What the app accesses

- Location: only when the user enables nearby station sorting, automatic departure-station suggestions, or a Commute Routine.
- Calendar: only when the user taps Add to Calendar for a trip.
- Notifications and Live Activities: only when the user creates trip reminders, tracks a train, or sets up a Commute Routine.
- Subscription status: checked through Apple's StoreKit APIs to unlock GO transit watch Pro features.

## Live train tracking & Live Activities

When a user tracks a train, the app registers a single-use Apple push token for that Live Activity with our own update server (`live-activity-server/`, deployed on Vercel — not a third-party ad or analytics network). The server polls Metrolinx's live schedule for that specific trip and sends Lock Screen / Dynamic Island / CarPlay push updates while the app is closed. The token and trip details (stations, scheduled time) are used only to deliver that trip's updates, are never linked to the user's name or Apple ID, and are discarded once the trip ends or tracking stops.

## Data issue reports

Reporting a data issue from trip detail (`ReportDataIssueSheet.swift` → `POST /api/data-issues`) sends the selected issues, optional rider notes, the trip snapshot (schedule, live status, platform, stops), app/iOS version, device model, the diagnostics log and up to 4 optional rider-picked screenshots/photos to our Vercel server, which forwards it to a private team Discord webhook held only on the server. Photos come from the system `PhotosPicker` (no photo library permission; the app only sees picked images), are downscaled to ≤1600px and re-encoded as JPEG on device (drops EXIF/GPS/camera metadata), and the server strips JPEG metadata segments again before forwarding. Sent only when the rider taps send; no name, email or location. App Privacy label: consider declaring **User Content → Photos or Videos** (not linked to identity, not used for tracking, purpose App Functionality) alongside the existing Customer Support / Other User Content entries.

## Feature Requests board

Submitting or upvoting an idea on the in-app Feature Requests board (`FeatureRequestService.swift`) stores the request text and an anonymous, random device identifier (Firebase Anonymous Authentication) in our Firebase/Firestore database so other users can see and vote on open ideas. New requests are also forwarded to a private team Discord webhook so we see feedback quickly. Users are told not to include personal information in a request, since request text is visible to other app users.

## Line and station alert notifications

When you opt into line or station service alerts, the app sends an APNs device token, a random installation identifier, your selected line/station codes, and delivery fingerprints to our update server. These are used only to send matching service notifications while the app is closed and prevent duplicates. Disabling these alerts removes the active subscription when the app next connects. Subscription and delivery records expire after six months without an app refresh; no name, Apple ID, or device location is included.

## Product analytics & session replay

Product analytics are on by default and can be turned off with **Share usage analytics** in Settings (`AppAnalytics.swift`). When on, the app sends named screen views and a small set of feature events (paywall views, selected plans, purchase outcomes, saved trips, train tracking, reminders, onboarding and search steps, line or bus route code) to PostHog, tied to a random installation identifier. It also records session replays for a portion of sessions, tied to the same identifier. A replay is a series of screen captures plus where you tapped. It can show what's on screen in the app, such as lines, stations, times, searches you've picked, your saved trips and your settings. Text fields, photos you attach, ads and the trip map are hidden, along with your distance from a station. The main map can appear, but your location dot isn't shown on it, and it's hidden after you centre it on yourself. If you sort stations by distance or let the app choose your nearest station, a replay can show that station or order. Replays do not capture text as it appears in fields you type in, photos, network requests, or console logs. Events never include stations or trip numbers. PostHog's IP-based location lookup is disabled. Analytics are never used for advertising or cross-app tracking; PostHog retains data for up to one year. Deletion requests: `harryux@outlook.com`.

## Sharing a trip

Sharing a trip creates a link containing only public route details (stations, line, time) — never location or identity. Link previews are rendered by our Cloudflare Worker (`workers/trip-og/`) before handing off to the app or web trip page.

## Advertising and tracking

- Free-tier riders see native ads from Google AdMob (Google Mobile Ads SDK). Pro riders never see ads.
- The SDK collects the advertising identifier (IDFA, only with permission), an app-specific device identifier (IDFV), approximate location from IP address, ad interactions, and basic diagnostics to serve and measure ads.
- The app shows Apple's App Tracking Transparency prompt once, after onboarding, to riders without a Pro purchase. Declining still shows ads, just not personalised ones; no feature depends on the answer. Users can change it in iOS Settings > Privacy & Security > Tracking.
- We do not sell personal data or share it with data brokers.

## Data sharing

- Metrolinx Open Data: public schedule, live departure, and service alert requests (no personal data attached).
- Apple: StoreKit purchase/subscription status and APNs delivery for notifications and Live Activities.
- Firebase (Google): anonymous Feature Requests board storage only, as described above.
- PostHog: product analytics and session replays, as described above, only while Share usage analytics is on.
- Our own servers (Vercel) and private team Discord: Live Activity updates, opted-in line/station alert notifications, and user-submitted data issue reports, as described above.
- Support emails are sent only when the user chooses to contact support.
- Google AdMob: ad delivery and measurement for free-tier riders, as described above.
- No data is shared with data brokers.

## Children's privacy

GO transit watch is not directed at children under 13, and we do not knowingly collect personal information from children.

## User choices

- Users can deny or revoke location, calendar, and notification permissions in iOS Settings.
- Users can stop train tracking at any time, which ends push updates for that trip immediately.
- Users can turn off product analytics and session replay with Share usage analytics in Settings.
- Users can manage or cancel GO transit watch Pro in App Store subscription settings.
- Support requests can be sent to `harryux@outlook.com`.

## Changes to this policy

Material changes will be reflected on this page (and the in-app copy) with an updated "Last updated" date.
