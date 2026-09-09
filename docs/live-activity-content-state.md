# Live Activity ContentState contract

Shared between the iOS widget extension and `live-activity-server` APNs payloads.

## Source of truth

Swift: `TripReminderActivityAttributes.ContentState` in `Go Transit-Tracker/Shared/TripReminderModels.swift`

Golden JSON: `live-activity-server/fixtures/content-state-tracking.json`

Swift sample builder: `LiveActivityPushJSON.sampleTrackingState`

## Encoding rules

1. **Default JSONEncoder** — no custom date strategies; Apple rejects them for push.
2. **Dates** — JSON numbers: seconds since **2001-01-01 00:00:00 UTC** (Swift reference date).
3. **Keys** — camelCase matching Swift `CodingKeys`.
4. **Size** — static attributes + dynamic `content-state` must stay under **4096 bytes**.
5. **Optional fields** — encode as JSON `null` when absent (`lineCode`, `statusDetail`, platforms, motion fields for reminders).

## Fields

| Key | Type | Notes |
|-----|------|-------|
| `kind` | `"tracking"` \| `"reminder"` | |
| `routeLabel` | string | |
| `departureDate` | number | Swift reference date |
| `arrivalDate` | number | Swift reference date |
| `lineName` | string | |
| `lineCode` | string \| null | |
| `statusLabel` | string | e.g. On Time, Departed, Arrived |
| `statusDetail` | string \| null | e.g. +5m |
| `fromPlatformText` | string \| null | origin board |
| `toPlatformText` | string \| null | destination board |
| `stopPlatforms` | object | canonical stop code → platform label for every trip stop |
| `isInMotion` | boolean \| null | tracking only |
| `atStationCode` | string \| null | tracking only |
| `atStationName` | string \| null | tracking only |
| `stopCodes` | string[] | ordered spine |
| `lastPassedIndex` | number | -1 when none passed |

## Validation

```bash
cd live-activity-server && npm run test:fixture
```

Server builds ContentState via `lib/trip-updater.ts` → `buildContentState`, mirroring `LiveActivityContentStateBuilder.swift`.
