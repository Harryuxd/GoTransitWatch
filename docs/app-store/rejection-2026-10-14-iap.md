# October 14, 2026: Guideline 2.1(b), missing purchase submission

App: GO transit watch, Apple ID 6761866826, bundle com.harryuxd.gotransittracker.
Rejected version: 1.0 (151). Submission: 831107b4-f04e-4143-bc4f-1533ebec075b.

## Confirmed in App Store Connect

| Item | Product ID | Status / blocker |
| --- | --- | --- |
| Monthly | go_transit_rider_pro_monthly | Prepare for Submission; review screenshot missing |
| Yearly | go_train_watch_pro_yearly | Prepare for Submission; localization was missing and has now been added; review screenshot missing; 1 Year Upfront availability still shows Set Up Availability |
| Lifetime | go_transit_rider_pro_lifetime | Prepare for Submission; existing review screenshot explicitly reports incorrect dimensions |
| Subscription group | 22026045 | Prepare for Submission; must accompany the first subscription submission |

The app's current purchase lookup supports all three existing product IDs (lifetime through its fallback list). Do not create duplicate products or delete existing IDs to fix this rejection.

Yearly display information saved in English (Canada): GO transit watch Pro Yearly; Full Pro access with an annual subscription.
Yearly current configured Canadian price was $29.99. No prices or availability were changed during this investigation.
Yearly Family Sharing was enabled and verified in App Store Connect on October 14, 2026, matching monthly, lifetime, and the public version description. Apple states that enabling Family Sharing cannot be reversed.

## Remaining preparation

1. Capture current native Pro purchase screen screenshots, showing the actual monthly/yearly/lifetime options and what they unlock. Supply original device-sized screenshots that meet Apple's supported screenshot dimensions. Do not use old branding screenshots or marketing artwork as replacements for the review screenshots.
2. Upload valid review screenshots to all three products.
3. Configure the yearly upfront subscription's intended availability. Keep the annual product distinct from the optional monthly-payment-with-12-month-commitment offering.
4. Add each product and the subscription group to the same draft submission as app version 1.0. Creating a product or using it in TestFlight does not submit it for App Review.
5. Upload/select a new binary as Apple explicitly requested. The local project currently has build number 152; choose a higher unused number if 152 has already been uploaded.
6. Verify the review submission lists the app version, three products, and subscription group together. User performs final submission. No reviewer message was sent during this investigation.

Apple submission instructions: https://developer.apple.com/help/app-store-connect/manage-submissions-to-app-review/submit-an-in-app-purchase
Apple review screenshot requirements: https://developer.apple.com/help/app-store-connect/reference/in-app-purchases-and-subscriptions/in-app-purchase-information

The older asc-iap-privacy-setup.md contains obsolete pricing and an instruction to retire monthly. It is not the current product plan; the live app and review notes include monthly, yearly, and lifetime.

## Preparation completed October 14, 2026

- Original 1179 × 2556 phone screenshots saved under review-screenshots/.
- pro-purchase-options.png uploaded and processed successfully for monthly, yearly, and lifetime. The lifetime invalid-dimensions warning is gone. Review instructions saved on all three products.
- Canadian yearly starting price changed to $19.99 at the user's explicit choice, retaining other storefront prices. Monthly verified $1.99 CAD; lifetime verified $59.99 CAD.
- Yearly upfront availability set to the same 132 storefronts and future-storefront preference as monthly: Canada plus Africa/Middle East/India, Latin America/Caribbean, and Asia Pacific. Existing monthly selection excludes USA and Europe; those selections were preserved.
- Monthly, yearly, subscription group, and lifetime are now in ONE draft, showing Items Ready to Submit (4). Separate temporary drafts were consolidated. Only validation blocker shown: add an app version for iOS.
- No final Submit for Review action performed, and no reviewer message sent.
- Local ProPaywallView.swift yearly fallback text changed from $29.99 to $19.99, and root GoTransitTracker.storekit yearly test price/billing-plan values changed to 19.99. Both StoreKit configurations parsed and their yearly prices matched 19.99. The change is copy/test configuration only; no purchase logic changed.

## Debug purchase testing

Force free tier is a persisted DEBUG override that sets isProActive false after evaluating real transactions. For a real entitlement test, turn Force free tier OFF and Grant Pro OFF, then refresh/relaunch; use Restore purchases if necessary. The setting remains across relaunches. It is compiled out of Release builds.
