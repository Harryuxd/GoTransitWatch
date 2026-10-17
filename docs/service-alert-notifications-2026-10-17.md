# Repeated service alerts and notification navigation

The reported bulletin was Metrolinx message M0000528248. Production delivery history matched the identical title/body with posting times 00:12:57, 00:13:22, 00:15:27, and 00:16:58 on October 17. The old fingerprint included posting time (also used as the decoded start-date fallback), so metadata-only republications notified again.

The app and backend now fingerprint passenger-visible message text instead. Posting-time/status changes and whitespace-only refreshes do not trigger another notification; changed message text still does. Existing delivery records migrate silently where their legacy fingerprint matches. Read/acknowledgment records recognize the legacy format. Local fallback notification processing is serialized to prevent simultaneous refreshes from scheduling the same alert twice.

The backend groups installation records sharing an APNs token/environment, uses the latest registered preferences, and combines their delivered history. This avoids duplicate pushes after reinstalls. Single-alert pushes include full alert detail when the APNs 4KB limit permits; larger messages retain the short notification and load full details in the app.

Notification taps persist a pending alert request before publishing the app event. The root drains this on appearance/activation, waits for an existing paywall/Settings/feature modal to dismiss, and opens the specific service-alert sheet. Multiple-alert summaries open the alerts inbox. The app prefers matching cached/live alert data, refreshes it from the feed, and can show the notification's full detail offline. Older notifications without full detail clearly label their fallback as a preview and provide the Metrolinx source link.

Backend deployment: dpl_7jphhanSc87fC6zShb5bCcB25Czm, promoted to go-tracker-live-activity.vercel.app. TypeScript checking and all 39 backend tests passed; unauthenticated cron requests still return 401. Scheduled production polls at 00:30 and 00:32 after promotion both reported pushed=0, errors=0.

App fixes require a replacement iOS build; no archive/upload/submission was performed here. All 12 targeted iOS regression tests passed. The native iPhone 18 Pro simulator test opened the full service-alert sheet from a queued cold-launch tap with networking disabled and the free tier enforced, without showing a paywall. These are simulator checks; physical APNs notification taps require the updated app on the phone.
