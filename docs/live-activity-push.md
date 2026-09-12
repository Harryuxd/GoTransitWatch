# Live Activity data freshness

## What keeps the Island updated

| Mechanism | When it works | Reliability |
|-----------|---------------|-------------|
| In-app poll (`TrainTrackingManager`, `ReminderManager`) | App foreground / briefly background | High while process is awake |
| `beginBackgroundTask` | ~tens of seconds after leaving app | Short window only |
| `BGAppRefresh` | iOS chooses when to wake the app | **Best-effort** — can be minutes to hours, or never |
| ActivityKit push (`live-activity-server`) | App suspended or killed | **Required** for closed-app freshness |

The widget extension **cannot fetch Metrolinx data**. Countdown timers and spine animation can still tick from the last stored dates — that does not mean live delay/platform data is fresh.

## Closed-app path (implemented)

1. App starts Live Activity with `pushType: .token`
2. `pushTokenUpdates` → `POST /api/sessions` on `live-activity-server`
3. Vercel cron polls Metrolinx and sends APNs `liveactivity` updates
4. Untrack / end → `DELETE /api/sessions`

See `live-activity-server/README.md` for deploy steps.

## BGAppRefresh expectations

Do **not** rely on BGAppRefresh to keep a 45+ minute trip live. It is registered as a supplement (`earliestBeginDate +15s`) but iOS schedules it opportunistically. Comments in `TrainTrackingManager.scheduleBackgroundRefresh()` document this.

On cold launch, `restoreIfNeeded()` re-attaches to persisted sessions, re-registers push tokens, and refreshes once immediately.

## App configuration

Info.plist keys:

- `LiveActivityPushBaseURL`
- `LiveActivityPushSecret`
- `UIBackgroundModes` includes `remote-notification`

ContentState contract: `docs/live-activity-content-state.md`
