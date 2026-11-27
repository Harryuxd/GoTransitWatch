# Proposal

## Why

On the CarPlay arrival card ("Arrived at Brampton" / "Arriving at …"), the yellow chip shows a train icon next to a bare number ("🚆 2"). The icon doesn't say *what* the number is. At a glance while driving or walking off the train, a rider can't tell it's a platform, and the icon repeats the GO logo in the header. Spelling out "Platform 2" makes the chip clear without adding any rows.

## What Changes

- The arrival-card platform chip on the small Live Activity family (CarPlay Dashboard, Apple Watch Smart Stack) drops the vehicle icon and shows text: **"Platform 2"**.
- Two-platform values keep their existing compact form inside the same text ("Platform 2/3").
- The chip still appears only when Metrolinx has published a destination platform. When there's no platform, it stays hidden, as it does today.
- The chip shows in both "Arriving at" and "Arrived at" states, because both states share it today. Keeping them identical avoids the chip changing shape at the moment the train arrives.
- Pre-departure and on-board chips (walk-icon departure platform, flight-style columns) are **not** changed.
- No change to Free vs Pro gating: Live Activities / CarPlay tracking stay Pro, and platform numbers stay Pro (`platformNumbers`).

## Capabilities

### New Capabilities
- `carplay-live-activity`: What the small-family Live Activity card (CarPlay Dashboard / Watch Smart Stack) shows a rider while tracking a train, starting with the arrival card's destination platform chip.

### Modified Capabilities
- None (no existing specs in `openspec/specs/`).

## Impact

- `GoTransitTrackerWidgets/TripReminderLiveActivity.swift`: `smallArrivalPlatformChip(_:)` (used by `smallArrivalCard`).
- `GoTransitTrackerWidgets/Localizable.xcstrings`: reuses the existing `Platform %@` key, which already has all 7 Ontario locales. No new strings are expected.
- Affects CarPlay and Apple Watch (both render `ActivityFamily.small`). Lock Screen, Dynamic Island, and Home Screen widgets are unaffected.
- No server or push payload changes (`live-activity-server/` untouched).
