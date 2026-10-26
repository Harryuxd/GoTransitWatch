# App Privacy Questionnaire Notes

## Tracking

- Tracking across apps/websites: **Yes** — Google AdMob (Google Mobile Ads SDK) for free-tier ads
- ATT prompt: **Yes** — system prompt once after onboarding for riders without a Pro purchase; no custom pre-prompt (5.1.1(iv)). PostHog stays first-party analytics, not used for tracking.
- Advertising SDKs: **Yes — Google Mobile Ads (AdMob)**, native ads only, free tier only

### Added for AdMob (declare these in App Store Connect)

Per Google's App Store data disclosure guidance for the Google Mobile Ads SDK:

| Data type | Purposes | Linked to user | Used for tracking |
|---|---|---|---|
| Identifiers → **Device ID** (IDFA with permission, IDFV) | Third-Party Advertising, Analytics | No | **Yes** |
| Location → **Coarse Location** (from IP) | Third-Party Advertising, Analytics | No | **Yes** |
| Usage Data → **Product Interaction** (ad taps/views) | Third-Party Advertising, Analytics | No | **Yes** |
| Usage Data → **Advertising Data** | Third-Party Advertising, Analytics | No | **Yes** |
| Diagnostics → **Crash Data**, **Performance Data**, **Other Diagnostic Data** | Analytics | No | No |

Merge these with the existing rows below (e.g. Device ID and Product Interaction already exist for PostHog/Firebase — add the new purposes and set tracking to Yes). Re-check Google's current list before submitting: https://developers.google.com/admob/ios/privacy/data-disclosure
- Third-party analytics SDK: **Yes — PostHog** (screen views, feature events, masked session replay; on by default, opt-out via Settings → Share usage analytics; GeoIP disabled)

## Data categories to declare in App Store Connect

Use **App Privacy** → **Get Started** → answer for data **linked to the user** unless noted.

### Precise Location

- **Collected:** Yes (when user enables location-based features)
- **Linked to user:** No (not tied to account — no account exists)
- **Used for tracking:** No
- **Purpose:** App Functionality (nearby station sorting, optional auto-switch departure station)
- **Not required** for core schedule, map, Plan, Union, or Alerts

### Coarse Location

- Not collected separately (When In Use only)

### Purchases

- **Collected:** Yes (subscription / lifetime status via StoreKit)
- **Linked to user:** Yes (Apple ID purchase record — handled by Apple)
- **Used for tracking:** No
- **Purpose:** App Functionality (unlock GO transit watch Pro features) **and Analytics** (PostHog `paywall_plan_selected` / `purchase_success` / `purchase_cancelled` events with plan name)

### Product Interaction

- **Collected:** Yes — PostHog named screen views, feature events, and session replay touch positions
- **Linked to user:** No (random PostHog installation ID; no account, name, email, or Apple ID)
- **Used for tracking:** No
- **Purpose:** Analytics

### Other Usage Data

- **Collected:** Yes — PostHog session replay (masked wireframe of screen layout; all text and images masked; no network or console capture)
- **Linked to user:** No
- **Used for tracking:** No
- **Purpose:** Analytics

### Diagnostics / Other Diagnostic Data

- **Collected:** Yes — only when a rider explicitly submits a **Report Data Issue** on a trip (`ReportDataIssueSheet` → `POST /api/data-issues`), which includes the app's diagnostics log, app/iOS version, device model, and the trip snapshot so we can investigate transit data problems. (No automatic crash reporter SDK; PostHog error autocapture and replay console/network capture are off.)
- **Linked to user:** No (no name, email, Apple ID, or location attached)
- **Used for tracking:** No
- **Purpose:** App Functionality

### User Content

- **Collected:** Yes — optional notes in **Report Data Issue** submissions (and Feature Requests board when enabled)
- **Linked to user:** No (not tied to Apple ID or an account)
- **Used for tracking:** No
- **Purpose:** App Functionality
- Favorites, routes, and reminders remain stored on device / App Group only (not collected on servers)

### Contact Info

- Not collected (support email is user-initiated, not stored by app)

### Identifiers

- **Collected:** Yes — anonymous Firebase device identifier (Feature Requests board), Apple push tokens (Live Activity tracking and opted-in line/station alerts), and a random PostHog installation ID (analytics)
- **Declare as:** Device ID — Purposes: App Functionality + Analytics — Linked: No — Tracking: No
- Not collected for advertising; not sent to any ad network
- **Push tokens:** sent only to our own `live-activity-server` (Vercel) to deliver Live Activity updates for the specific trip being tracked; discarded when tracking stops. For opted-in line/station alerts, the APNs device token, random installation ID, selected line/station codes and delivery fingerprints are stored to deliver matching notifications while the app is closed; the active subscription is removed on opt-out and records expire after six months without an app refresh
- Device identifiers otherwise not sent to developer servers

## Permission matrix (Info.plist)

| Permission | When requested | Purpose |
|------------|----------------|---------|
| Location (When In Use) | Routes tab (system prompt) or Settings toggle | Nearby stations, optional auto-switch FROM |
| Tracking (ATT) | Once, right after onboarding, riders without a Pro purchase (system prompt only) | Personalised AdMob ads |
| Calendar (Write Only, iOS 17+) | Add to Calendar action | Create calendar event for a departure |
| Notifications | Onboarding opt-in, line/station alerts, or trip reminders | Service alerts and leave-soon alerts |
| Live Activities | Trip reminder / tracking | Lock Screen & Dynamic Island status |

## App Privacy questionnaire walkthrough (App Store Connect)

1. Sign in at [App Store Connect](https://appstoreconnect.apple.com) → **Apps** → **GO transit watch**
2. Open **App Privacy** in the left sidebar
3. **Do you or your third-party partners collect data from this app?** → **Yes** (location when enabled, purchase status, PostHog analytics, identifiers, user-submitted data issue reports / diagnostics)
4. For **Location** → Precise Location:
   - Used for App Functionality
   - Not used for tracking
   - Not linked to identity (no account)
5. For **Purchases**:
   - Used for App Functionality
   - Linked to user (Apple handles billing)
   - Not used for tracking
6. **Purchases** → also tick **Analytics** as a purpose
7. **Usage Data → Product Interaction**: Analytics, not linked, not tracking
8. **Usage Data → Other Usage Data**: Analytics, not linked, not tracking
9. **Identifiers → Device ID**: App Functionality + Analytics, not linked, not tracking
10. **User Content → Other User Content**: App Functionality, not linked, not tracking
11. **Diagnostics → Other Diagnostic Data**: App Functionality, not linked, not tracking (user-submitted Report Data Issue diagnostics log)
12. Confirm **No** for Tracking and Advertising Data
13. Publish privacy answers when complete

The bundled `PrivacyInfo.xcprivacy` manifests (app + widget) declare the same data types and the UserDefaults / file-timestamp required-reason APIs.

## Privacy Policy URL

https://gotrainwatch.ca/legal/privacy

## Terms URL

https://gotrainwatch.ca/legal/terms
