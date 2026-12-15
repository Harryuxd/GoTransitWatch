# Manual app announcements

The private page is `/api/announcements` on the existing live-activity backend. It sends ordinary APNs alert notifications, separately from Live Activities and automatic line/station alerts. It does not schedule future delivery: open it whenever an announcement is needed.

Production page: [GO transit watch announcements](https://go-tracker-live-activity.vercel.app/api/announcements). Deployment `dpl_FsHpqnpayrs6nynEtRG6MZrQMUhy` was staged, authenticated, previewed without sending, and promoted. The initial production audience was zero devices. Backend verification passed 97 tests, TypeScript checking, and the content-state fixture; the iOS simulator build and four focused notification tests passed. No iOS archive/upload or user notification send was performed.

Sign in with username `admin` and the dedicated `ANNOUNCEMENT_ADMIN_SECRET` password. The generated production password is kept locally in the ignored, owner-readable file `live-activity-server/.env.announcements-admin.local`. Never commit it, put it in a URL, embed it in the app, or use the app's shared registration secret as the admin password. To rotate it, update that Vercel production variable and redeploy. Use HTTPS.

## Sending

1. Choose **App Store & TestFlight · production** for released users. Development/sandbox is a separate audience.
2. Enter the title and message. Use this channel for important operational app updates, such as outages and maintenance. Marketing would need its own explicit opt-in.
3. Optionally expand **Send a test to your device** and enter an ordinary APNs token matching the environment. A Live Activity token cannot receive this alert. Test sends are marked `[TEST]` and target only that token.
4. Select **Preview & count recipients**, review the text and audience, then **Send announcement** and confirm.
5. Keep the page open until it finishes. It reports Apple acceptance, failures, skipped devices, and uncertain transport results. Apple acceptance is not proof the user saw the message.

The page sends ten devices per request. A campaign is valid for one hour; its message and recipient snapshot are fixed at preview time. Reloading offers **Resume last campaign**, which scans the same campaign without repeating any attempted device. Do not create a new campaign just to retry an uncertain result: Apple might already have accepted that attempt. Existing Notification Center items use a campaign-specific collapse ID. APNs can retain the notification for up to one hour after each send attempt; expiration is a cutoff, not a schedule.

## Who receives it

Only installations running the updated registration code, with iOS notification permission and **Settings → Notifications → App announcements** enabled, enter the announcement registry. That preference defaults on for operational app updates and is independent of followed lines/stations. Devices whose last registration predates this feature are excluded. A new iOS release and an app launch are required to grow this audience; deployment alone cannot retroactively enroll all existing installs.

The app refreshes registration on launch/activation, token callbacks, and preference changes. Registration uploads an `announcementsEnabled` flag alongside the existing service-alert subscription. The backend stores a separate announcement audience index, preserves tokens for announcement-only devices, and keeps a revision tombstone when both channels are disabled. It rejects older in-flight registrations and expires records after 180 days without refresh.

The sender deduplicates tokens within an environment, rechecks the current installation's permission and token before each attempt, and removes invalid-token subscriptions only when their registration revision still matches. No device tokens are exposed by the admin page. APNs credentials remain on the backend. Administrator actions require a separate password, and cross-site browser send requests are rejected.

## Apple console

Apple's Push Notifications Console can manually test an alert to an ordinary device token. Its **broadcast on channel** mode delivers Live Activity updates, not a normal all-user announcement. For a device alert use topic `com.harryuxd.gotransittracker`, push type `alert`, a matching environment, and an `aps.alert` payload. App Store/TestFlight tokens use production. `apns-expiration` specifies when Apple should stop attempting delivery; it does not schedule a notification.

References: [Apple Push Notifications Console](https://developer.apple.com/notifications/push-notifications-console/), [sending notification requests to APNs](https://developer.apple.com/documentation/usernotifications/sending-notification-requests-to-apns).

## Send history

- **2026-12-15 — Extra 30 days of Pro:** campaign `c79e436a-be48-4008-ace6-a038773d27af`, production. Title: “30 more days of Pro, on us”. Message: “Thanks for riding with GO transit watch. Update to the latest version and open the app to get 30 more days of every Pro feature, free.” All 106 eligible devices were accepted by APNs; zero failed, skipped, or uncertain attempts. Sent after confirming App Store version 1.3.2 (released 2026-12-14) and that `https://gotransitwatch.ca/app-config.json` served grant `2026-12-extra-30`. Acceptance does not establish delivery or readership. Do not repeat this campaign as a retry.
- **2026-12-06 — App update announcement:** campaign `0c9b8c21-0d05-422f-90b2-868478fc1a67`, production. Title: “GO transit watch 1.3 is here”. Message: “Update in the App Store for the new Buses tab, improved Search and more languages.” All 89 eligible devices were accepted by APNs; zero failed, skipped, or uncertain attempts. Version 1.3 and its release notes were verified against Apple's live Canada lookup before sending. Acceptance does not establish delivery or readership. Do not repeat this campaign as a retry.
