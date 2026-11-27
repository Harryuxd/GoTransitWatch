# Design

## Context

`smallArrivalCard` in `GoTransitTrackerWidgets/TripReminderLiveActivity.swift` renders the CarPlay / Watch arrival card. Under the headline it calls `smallArrivalPlatformChip(_:)`, which today is an `HStack` of `Image(systemName: attributes.vehicleSymbol)` (`tram.fill`) plus the platform value on a yellow `LiveActivityTheme.platformBadge` capsule. The value comes from `destinationPlatformLabel`, which already strips the `P` prefix and returns `"2"` or `"2/3"`, or `nil` when the platform is unknown.

The widget String Catalog already contains `Platform %@` with translations for all supported locales (`needs_review` state in some).

## Goals / Non-Goals

**Goals:**
- Replace the icon with a localized "Platform <value>" label in the arrival chip only.
- Keep the chip's colour, capsule shape, and position.

**Non-Goals:**
- Pre-departure (`smallPreDepartureCard`) and on-board/flight-column platform pills keep their walk/vehicle icons.
- No change to how the platform value is resolved or when it appears.
- Bus "Gate" wording: bus and mixed trips never start a Live Activity, so the `isBus` branch is unreachable here. The existing `P`→`G` substitution stays as-is and no new "Gate" string is added.

## Decisions

- **Reuse `String(localized: "Platform \(platform)")`** (the existing `Platform %@` key) instead of adding a new key. This means no new translations and it matches Lock Screen / widget wording. A new chip-specific key was considered for a shorter form ("Plat. 2"), but it was rejected: abbreviations read poorly and would need new translations in 7 locales.
- **Fit with `.lineLimit(1)` + `.minimumScaleFactor(~0.75)`** at the current text size (`platformPillTextSize + 2`), keeping `.fixedSize(horizontal:)` off so the text can shrink when a locale is wide. The headline above already uses the same shrink-to-fit pattern.
- **Weight**: drop from `.heavy` to `.bold` so the longer text doesn't feel louder than the headline. Final weight is checked visually in the simulator.
- **Accessibility**: the parent card already combines children and sets an explicit label (`headline + ", Platform N"`), so the chip's own `accessibilityLabel` is redundant. Keep the card-level label as the single source of truth so VoiceOver reads the platform once.

## Risks / Trade-offs

- [Wide locales (pa, hi) overflow the Dashboard slot] → Shrink-to-fit plus a manual check in the CarPlay simulator for each locale. If it's still too wide, fall back to the scale factor floor rather than truncating.
- [Some `Platform %@` translations are `needs_review`] → No change in state. They were already shipping on other surfaces.
