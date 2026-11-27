# Tasks

## 1. Arrival chip text label

- [x] 1.1 In `GoTransitTrackerWidgets/TripReminderLiveActivity.swift`, change `smallArrivalPlatformChip(_:)` to remove the `Image(systemName: attributes.vehicleSymbol)` and render `String(localized: "Platform \(platform)")` (reusing the existing `Platform %@` key and comment) with `.lineLimit(1)` and `.minimumScaleFactor(0.75)`. Keep the yellow capsule, black foreground, and padding. Verify the widget extension builds.
- [x] 1.2 Remove the chip-level `.accessibilityLabel` so the card's combined label ("<headline>, Platform N") is the only announcement. Verify with Accessibility Inspector that VoiceOver reads the platform once.
- [x] 1.3 Confirm that pre-departure and on-board platform pills (`smallFamilyDeparturePlatformPill`, flight columns) are unchanged. Verify by diffing: only `smallArrivalPlatformChip` is touched.

## 2. UI states

- [x] 2.1 Known platform: on the DEBUG Live Activity phases screen, drive the Arriving and Arrived phases with destination platform "2". Verify the CarPlay simulator card shows "Platform 2" with no train icon (compare against the reference screenshot of "Arrived at Brampton").
- [x] 2.2 Two platforms: set the destination platform to "2 | 3". Verify the chip reads "Platform 2/3" on one line.
- [x] 2.3 No platform (the empty / not-yet-published state): clear the destination platform. Verify no chip and no "Platform --" placeholder render. Loading and error states don't apply, because the card only renders from delivered ActivityKit state and the stale path is unchanged.
- [x] 2.4 Apple Watch Smart Stack (also `ActivityFamily.small`): verify that the same arrival card renders "Platform 2" without clipping.

## 3. Localization

- [x] 3.1 No new strings: verify `Platform %@` in `GoTransitTrackerWidgets/Localizable.xcstrings` has entries for en, fr-CA, zh-Hans, zh-Hant, pa, es-MX, and hi, and that no new key was extracted after building (`git diff` on the catalog shows no added keys).
- [x] 3.2 Run the app with `-AppleLanguages (pa)` and `(hi)` plus a two-platform value. Verify the chip fits the CarPlay Dashboard slot without truncating the number and the headline stays visible.

## 4. Project memory

- [x] 4.1 Update `memory.md`: add a dated Recent change log bullet ("CarPlay arrival chip shows 'Platform N' text instead of the train icon") and bump **Last updated**. Verify the file diff contains both edits.
