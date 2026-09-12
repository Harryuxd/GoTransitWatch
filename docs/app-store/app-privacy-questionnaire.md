# App Privacy Questionnaire Notes

## Tracking

- Tracking across apps/websites: **No**
- ATT prompt: **No**
- Advertising SDKs: **No**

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
- **Purpose:** App Functionality (unlock GO Rider Pro features)

### Product Interaction (optional — only if Apple asks about in-app analytics)

- Not collected in this build (no analytics SDK)

### Diagnostics / Crash Data

- Not collected in this build (no crash reporter SDK)

### User Content

- Not collected on servers (favorites, routes, reminders stored on device / App Group only)

### Contact Info

- Not collected (support email is user-initiated, not stored by app)

### Identifiers

- Not collected for advertising
- Device identifiers not sent to developer servers

## Permission matrix (Info.plist)

| Permission | When requested | Purpose |
|------------|----------------|---------|
| Location (When In Use) | Onboarding opt-in or Settings toggle | Nearby stations, optional auto-switch FROM |
| Calendar (Write Only, iOS 17+) | Add to Calendar action | Create calendar event for a departure |
| Notifications | Trip reminder creation | Leave-soon alerts |
| Live Activities | Trip reminder / tracking | Lock Screen & Dynamic Island status |

## App Privacy questionnaire walkthrough (App Store Connect)

1. Sign in at [App Store Connect](https://appstoreconnect.apple.com) → **Apps** → **Go train watch**
2. Open **App Privacy** in the left sidebar
3. **Do you or your third-party partners collect data from this app?** → **Yes** (location when enabled, purchase status)
4. For **Location** → Precise Location:
   - Used for App Functionality
   - Not used for tracking
   - Not linked to identity (no account)
5. For **Purchases**:
   - Used for App Functionality
   - Linked to user (Apple handles billing)
   - Not used for tracking
6. Confirm **No** for Tracking, Advertising Data, and third-party analytics
7. Publish privacy answers when complete

## Privacy Policy URL

https://legal-site-azure.vercel.app/privacy

## Terms URL

https://legal-site-azure.vercel.app/terms
