# App Store Connect — IAP & Privacy Setup

Manual steps for **GO transit watch**. Sign in at [App Store Connect](https://appstoreconnect.apple.com) first (browser login requires your Apple ID — the agent cannot sign in on your behalf).

## 1. Create / update in-app purchases

**App:** GO transit watch (`com.harryuxd.gotransittracker`)

### Subscription — GO transit watch Pro Yearly

1. **Features** → **In-App Purchases** → **Manage** (subscription group **GO transit watch Pro**)
2. **+** → **Auto-Renewable Subscription**
3. Product ID: `go_train_watch_pro_yearly`
4. Reference name: `GO transit watch Pro Yearly`
5. Duration: **1 Year**
6. Price: **$19.99 CAD** (Tier as close as possible in your storefront)
7. Display name: `GO transit watch Pro Yearly`
8. Description: `Unlock widgets, platform numbers, trip reminders, and train tracking.`
9. **No introductory offer** (first-month access is handled in-app)
10. Submit for review when metadata is complete

### Non-consumable — GO transit watch Pro Lifetime

1. **In-App Purchases** → **+** → **Non-Consumable**
2. Product ID: `go_train_watch_pro_lifetime`
3. Reference name: `GO transit watch Pro Lifetime`
4. Price: **$59.99 CAD**
5. Display name: `GO transit watch Pro Lifetime`
6. Description: `One-time unlock for widgets, platform numbers, reminders, and tracking.`
7. Family Sharing: **On** (optional, matches StoreKit config)

### Retire legacy monthly

- Remove or mark **Removed from Sale** the old `go_transit_rider_pro_monthly` product so reviewers only see yearly + lifetime.

## 2. Attach IAPs to app version

1. Open the app version you are submitting (e.g. **1.0**)
2. Scroll to **In-App Purchases and Subscriptions**
3. **+** → select **GO transit watch Pro Yearly** and **GO transit watch Pro Lifetime**
4. Save

Both must be **Ready to Submit** before the version can go to review.

## 3. App Privacy questionnaire

Path: **App Privacy** (left sidebar)

| Question | Answer |
|----------|--------|
| Collect data? | **Yes** |
| Tracking | **No** |
| Precise Location | **Yes** — App Functionality, not linked to identity, not for tracking |
| Purchases | **Yes** — App Functionality, linked to user (Apple ID), not for tracking |
| Purchases (purpose) | also **Analytics** (PostHog purchase events) |
| Product Interaction | **Yes** — Analytics, not linked, not for tracking (PostHog) |
| Other Usage Data | **Yes** — Analytics, not linked, not for tracking (PostHog masked session replay) |
| Device ID | **Yes** — App Functionality + Analytics, not linked, not for tracking |
| Other User Content | **Yes** — App Functionality, not linked (Feature Requests text) |
| Everything else (ads, contact, diagnostics, etc.) | **No** for this build |

Publish when complete. Full notes: `docs/app-store/app-privacy-questionnaire.md`

## 4. Version metadata checklist

- Privacy Policy URL: `https://gotransitwatch.ca/legal/privacy`
- Terms URL (support): `https://gotransitwatch.ca/legal/terms`
- Review notes: paste from `docs/app-store/review-notes.md`
- Mention 30-day in-app grace (not StoreKit trial) in review notes

## 5. Local StoreKit testing

Xcode scheme uses `GoTransitTracker.storekit` with:

- `go_train_watch_pro_yearly` — $19.99/year
- `go_train_watch_pro_lifetime` — $59.99 one-time

Run on simulator/device with StoreKit configuration attached to test purchases without ASC.
