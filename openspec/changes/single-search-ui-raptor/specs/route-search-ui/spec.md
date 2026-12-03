# Spec Delta

## Purpose

Defines the Search tab's route-entry surface: which search UI riders get, that there is exactly one such UI, and that no setting selects between search UIs. It exists so the shipped search experience is predictable and identical across build configurations.

## ADDED Requirements

### Requirement: Single RAPTOR search surface

The Search tab SHALL present exactly one route-entry surface — the RAPTOR-powered places search — for from/to route entry. There SHALL be no alternate or legacy search flow.

#### Scenario: Rider opens the Search tab

- **WHEN** a rider opens the Search tab
- **THEN** the RAPTOR places search surface is shown for entering the from and to of a route

#### Scenario: No legacy flow is reachable

- **WHEN** a rider interacts with the Search tab through any entry point (tab bar, deep link, onboarding hand-off)
- **THEN** only the RAPTOR places search is reachable and no legacy search flow can be presented

### Requirement: Identical search UI across build configurations

The search surface SHALL be the same in Release and Debug builds. The build configuration SHALL NOT change which search UI is presented.

#### Scenario: Release build

- **WHEN** the app runs as a Release (App Store / TestFlight) build
- **THEN** the Search tab presents the RAPTOR places search, the same surface a Debug build presents

### Requirement: No search-UI selector setting

The app SHALL NOT expose any user-facing or developer-facing setting that selects between search UIs. Any previously stored search-UI preference SHALL be ignored.

#### Scenario: Settings contain no search-UI toggle

- **WHEN** a rider opens Settings (including any Developer section)
- **THEN** there is no control that switches between search designs

#### Scenario: Stale stored preference is ignored

- **GIVEN** a prior install stored a search-UI design preference
- **WHEN** the app launches after this change
- **THEN** the stored preference has no effect and the RAPTOR places search is presented

### Requirement: Free and Pro gating unchanged

Consolidating to the single search UI SHALL NOT change Free vs Pro behavior. Free riders SHALL keep their preview limits and Pro riders SHALL keep full-day schedules, exactly as before this change.

#### Scenario: Free rider past grace

- **WHEN** a free rider past the grace period runs a search
- **THEN** results respect the existing free preview limit, unchanged by the UI consolidation

#### Scenario: Pro rider

- **WHEN** a Pro (or in-grace) rider runs a search
- **THEN** full-day schedules load as before, unchanged by the UI consolidation
