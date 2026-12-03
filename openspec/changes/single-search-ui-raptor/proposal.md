# Proposal

## Why

The redesigned places/RAPTOR search is hard-disabled in every Release build (`AppSettings.usesPlacesSearchDesign` returns `false` under `#else`), so TestFlight and the App Store always show the old search flow — the new UI can never ship while it sits behind a DEBUG-only developer toggle. RAPTOR planning itself is already always-on in Release (`plansWithRaptor`); only the UI is gated. We want one search surface — the new RAPTOR-powered one — and no toggle.

## What Changes

- **BREAKING (internal):** Make the new places/RAPTOR search the single, always-on search surface in `ShellAddRouteFlow`. Remove the old search flow entirely.
- Remove the Settings → Developer "Trial Search design" toggle and its backing state (`debugPlacesSearchDesign` / `usesPlacesSearchDesign`), including the `Keys` entry and decode/migration line in `AppSettings`.
- Remove branch logic that selected between the two designs (`usesPlacesDesign`, the `onChange(of:…Design) { model.reset() }` reset) and any `.both`-vs-`serviceMode` divergence that only existed to support the old flow.
- Sweep dependent references: previews, unit/UI tests, and onboarding that read the gate or render the old flow.
- No change to RAPTOR planning, the progressive-results pipeline, the time budget, or Free vs Pro gating (free riders keep preview limits; Pro keeps full-day schedules). This is a UI consolidation, not a planner or entitlement change.

## Capabilities

### New Capabilities
- `route-search-ui`: The Search tab's route-entry surface — which search UI riders get (the single RAPTOR-powered places design), that there is no legacy alternative, and that no user- or developer-facing setting selects between search UIs. Covers the from/to entry flow, mode handling, and the fact that the surface is identical across Debug and Release.

### Modified Capabilities
- None. No specs exist yet under `openspec/specs/`; the related `route-search-results` / `route-search-flow` behavior lives only in in-flight changes and is not modified here.

## Impact

**Code**
- `Views/Shell/ShellAddRouteFlow.swift`: delete the old-design branch; remove `usesPlacesDesign` and the design-change `onChange` reset; make the places flow unconditional.
- `App/AppSettings.swift`: remove `debugPlacesSearchDesign`, `usesPlacesSearchDesign`, its `Keys` entry, and the decode/migration line.
- `Views/Settings/SettingsView.swift`: remove the Developer "Trial Search design" toggle row.
- `Views/Shell/Search/*`, `Views/Onboarding/*`: remove any references to the gate or the old flow.
- Tests/previews: remove or update anything that toggled or rendered the legacy design.

**Behavior**
- Release/TestFlight riders now get the RAPTOR places search (the previously DEBUG-only UI). No stored setting is read for search-UI selection; the old `settings.debugPlacesSearchDesign` UserDefaults key becomes dead (migration: ignore/clear).

**Docs**
- Update `memory.md` (change log + Last updated) to record that search is now a single RAPTOR UI with no toggle.
