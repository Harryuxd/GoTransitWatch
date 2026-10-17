# October 16 review: replacement build checklist and reply draft

Reviewed submission: eb6f23b8-4f30-4cf6-97c5-113582e06856, version 1.0 (152).

## Local changes

- Location explanation has a single Continue action that opens the native location prompt. Paging away from this explanation also invokes the native request while authorization is undetermined. Denying permission retains manual station selection.
- Removed custom promo-code UI, redemption implementation, and promo-based entitlement grants. Previously stored promo values no longer grant access.
- Removed sandbox/TestFlight automatic Pro access. Sandbox purchases now exercise the ordinary StoreKit entitlement path.
- Settings > Subscriptions & payments > End free preview ends the installation's remaining automatic preview after confirmation. This option is available to all users during the preview, not just reviewers. It does not cancel or override verified purchases.
- No account/login system was added. Do not check Sign-in required or invent credentials.

## Preview and iPad follow-up

- Settings and the Pro screen show the remaining preview days (rounding a partial final day up to one). Settings distinguishes preview access, Debug Pro, subscriptions, and lifetime purchases.
- Ending the preview clears Debug Pro overrides. Old installations with an already-ended preview also discard the saved Debug grant at initialization. Actual verified App Store purchases remain valid.
- A free rider leaves an already-open Pro-only tab when access ends, including after relaunch. Entitlements refresh on foregrounding.
- During the active preview, the Pro status row is read-only and has no chevron. It does not open a paywall. Ending the preview exposes the ordinary purchase flow.
- iPad custom sheets use a bottom-edge anchor with the main panel width. Nested sheets use their own presenter's anchor. The origin remains available when the panel is collapsed. Pro uses the same native sheet path on iPad and retains full-screen presentation on iPhone.
- All 14 targeted tests passed on iPad: 8 preview tests, 5 paywall contract tests, and a native sheet geometry test covering both first-level and nested sheets.

## Build environment cleanup

Xcode was compiling ignored, identical ` 2.swift` copies and an untracked `OnboardingWelcomeGradient 2.metal` copy, producing duplicate definitions. These copies were verified against the originals and moved, with their directory structure preserved, to `/Users/harryoluarry/Documents/Go Transit-Tracker-build-backups/2026-10-16`. The canonical source files remain in the project.

## Validation

- Release simulator build succeeded for arm64 and x86_64.

- Nine targeted simulator tests passed: FreePreviewTests (4) and PaywallContractTests (5). Covered natural preview expiry, persistent manual preview ending, legacy promo values not granting Pro, and the free/Pro feature contract.
- Physical-device StoreKit purchase, restore, and onboarding permission checks remain part of the checklist below.

## Before resubmitting

Account blocker verified October 16: Business shows the Paid Apps Agreement as **New**, with a request to update legal entity information before signing. The account holder must complete the required legal, banking and tax setup until the agreement is **Active**. Apple requires an active agreement for sandbox and review purchases. Local StoreKit tests do not verify this account setup.

Product IDs in the app match the Monthly and Yearly products in subscription group 22026045. Canada Yearly is CA$19.99 in App Store Connect. Both local StoreKit files now use 19.99 for Yearly. Paywall pricing and disclosures use fetched StoreKit prices, with explicit loading/retry states instead of fallback dollar amounts or developer configuration errors.

Latest purchase validation: 20 tests passed, including local StoreKit product loading, verified Monthly/Yearly/Lifetime purchases with the preview ended, Pro unlocking, recovery after relaunch, unavailable-store messaging, and the read-only preview policy. Device sandbox/TestFlight purchase and restore checks remain required after activating the agreement.

1. Validate onboarding on a fresh install, including denying the native location permission and continuing with manual stations.
2. In TestFlight, open Settings > End free preview and confirm. With no existing StoreKit entitlement, verify the paywall appears and only the free features remain. Relaunch and verify the preview stays ended.
3. Select monthly, yearly, or lifetime, tap Continue, complete the Apple purchase sheet, and verify Pro unlocks and persists after relaunch. Test Restore purchase with an existing purchase. Turn off both DEBUG overrides when testing in Xcode; they do not ship in Release.
4. Archive/upload a new build containing these changes. Local project build number was 154 when work began; ensure the upload uses an unused build number.
5. Replace any purchase-review screenshots that still show the removed custom promo field with current screenshots.
6. Select the new build and ensure the purchase products and subscription group remain included with the app version in the review submission.
7. Update review notes and send the reply below only after the replacement build is uploaded and tested. Final submission remains with Harry.

## Reply draft (send after validation/upload)

Hello App Review,

We have addressed the reported issues in the replacement build:

5.1.1(iv): The location explanation now provides a single Continue action leading to the native iOS location permission request. The custom Not now action has been removed. Users can decline permission in the system prompt and continue with manual station selection.

3.1.1: We removed our custom promo-code redemption UI and implementation. Custom codes no longer unlock Pro features. Paid Pro access uses StoreKit In-App Purchase for the monthly subscription, yearly subscription, or lifetime non-consumable purchase.

2.1(b): GO transit watch does not require user registration or sign-in, and there are no login credentials to provide. Its initial 30-day free Pro preview is stored locally on each installation. It is not itself an auto-renewing subscription and does not charge the user automatically.

To access the same purchase flow as an installation whose preview has expired, open Settings > Subscriptions & payments > End free preview, then confirm End free preview. This option is available to every user during the free preview. It permanently ends the remaining preview on that installation without affecting existing StoreKit purchases. No login credentials are required.

After the preview expires or is ended, users without an active StoreKit purchase retain the next two departures and the GO network map. Pro features open a dismissible purchase screen. The purchase screen also appears on the first cold launch after the preview ends, and is accessible from Settings > GO transit watch Pro.

On that screen, select Pro Monthly, Pro Yearly, or Pro Lifetime and tap Continue. The app presents Apple's StoreKit purchase confirmation. After a verified successful purchase, Pro features unlock. Restore purchase is available for existing purchases. Monthly and yearly plans renew through the App Store; lifetime is a one-time purchase. Cancelling the purchase sheet leaves the free features available.

We also removed automatic Pro access based on the sandbox/TestFlight environment so you can test the ordinary purchase flow in the review environment. Please use a sandbox account without an existing active purchase to inspect the free tier; existing verified purchases continue to unlock Pro.

Thank you.


## Paywall and empty-board follow-up

- Continue occupies a fixed bottom safe-area inset. Phone and iPad-panel size renders check the CTA stays within the bottom 110 points, including the wrapped product-loading error.
- Only automatic launch/home prompts use the session limit. Every explicit locked-feature action can reopen the paywall after dismissal.
- Settings owns the paywall while its sheet is open; tab chrome owns it otherwise, and trip/station detail sheets have their own presenter. Locked native tab selections defer the modal request until the selection callback finishes.
- On iPhone, Routes and UP Express expose a header Get Pro button for free riders, including empty and short boards. iPad keeps the upgrade card below available trips and omits the duplicate header button. Upgrade cards no longer combine an ancestor tap gesture with their native button.
- Opening Service alerts publishes and persists seen content revisions, including undated/future-dated bulletins, and marks feed refreshes seen while the inbox is open. Changed bulletin content becomes unread again.
- Routes retains the next-service suggestion during refresh, recovers it when displaying cached schedules, and scans up to seven days for weekday-only service. Future-day cached departures do not count as today's board rows.

Validation: 26 targeted unit/StoreKit/rendering tests passed, plus the native iPad UI flow. The UI flow opens/closes My Trips twice, Union twice, Routes → UP Express → Routes Get Pro, and Settings Pro twice without restarting. The CTA stays at the bottom in phone/panel renders and native iPad paywalls. No build uploaded or review submitted by this change.


### iPhone verification (October 17)

The same native UI flow passed on iPhone 18 Pro, iOS 27.0, including repeated My Trips and Union gates, Routes/UP Express Get Pro, Settings Pro twice, and bottom-position assertions on the full-screen phone paywall. The simulator required a restart after a stale test-runner registration error; no app source changed during this verification. Screenshots are exported at `/tmp/go-transit-iphone-paywall-proof/`. This does not represent a physical-phone test.
