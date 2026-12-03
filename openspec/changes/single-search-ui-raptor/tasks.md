# Tasks

## 1. Make the RAPTOR places search unconditional

- [x] 1.1 In `ShellAddRouteFlow.swift`, make the places/RAPTOR flow the only rendered search; remove the `usesPlacesDesign` branch and the `onChange(of:…Design) { model.reset() }` reset. Verify: a Debug build shows the places search without toggling anything, and a Release build (or `#if DEBUG`-stripped preview) shows the same surface.
- [x] 1.2 Grep for symbols referenced only by the deleted old-flow branch and delete old-exclusive views/helpers while keeping shared ones. Verify: the project builds and `rg` finds no remaining references to the removed old-flow symbols.

## 2. Remove the Settings toggle

- [x] 2.1 Remove the Settings → Developer "Trial Search design" toggle row in `SettingsView.swift`. Verify: the Developer section builds and renders with no search-design control (check in a Debug run or preview).

## 3. Remove the AppSettings gate

- [x] 3.1 Remove `debugPlacesSearchDesign`, `usesPlacesSearchDesign`, the `Keys` entry, and the decode/migration line in `AppSettings.swift`; leave the orphaned `settings.debugPlacesSearchDesign` UserDefaults key untouched (ignored). Verify: the app compiles with no references to the removed members (`rg "PlacesSearchDesign"` returns only this change's docs) and launches without reading the key.

## 4. Sweep dependents and tests

- [x] 4.1 Update or remove previews, unit tests, and UI tests that toggled the gate or asserted the old design (e.g. anything setting `debugPlacesSearchDesign`). Verify: the full test suite builds and passes, with no test still flipping a search-design flag.
- [ ] 4.2 Verify onboarding and the Search deep link land on the places search. Verify: launching the Search deep link and the onboarding "start a search" hand-off both present the RAPTOR places search.

## 5. Docs

- [x] 5.1 Update `memory.md` (Recent change log + Last updated) to record that Search is now a single RAPTOR UI with no toggle and no legacy flow. Verify: the dated entry exists and the date is current.

## 6. Integration check

- [ ] 6.1 On device/TestFlight, confirm the new RAPTOR places search is what riders see (the reported "old UI in TestFlight" is gone) and a from→to route search completes. Verify: a Release/TestFlight build presents the places search and returns results for a known route (e.g. Brantford → Union).
