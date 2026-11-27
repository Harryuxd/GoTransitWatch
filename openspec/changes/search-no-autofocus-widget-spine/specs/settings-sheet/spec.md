# Spec Delta

## Purpose

Defines how quickly and smoothly the Settings sheet opens from the gear button, on first open and on every reopen.

## ADDED Requirements

### Requirement: Settings content is ready during the slide-up
When the rider taps the Settings gear, the sheet's real content (not a skeleton or blank area) SHALL be visible in the first frame of the slide-up animation. This SHALL hold on first open and on every reopen in the same session. Measured on device in a Release build.

#### Scenario: First open
- **WHEN** a rider taps the gear on the Search tab for the first time after launch
- **THEN** the Settings sheet slides up with its rows already drawn

#### Scenario: Repeated reopen
- **WHEN** a rider dismisses Settings and taps the gear again, three times in a row
- **THEN** each open shows the rows already drawn and is no slower than the first

### Requirement: Opening Settings does not hang the main thread
Opening Settings SHALL NOT block the main thread for 100 ms or more between the gear tap and the end of the slide-up.

#### Scenario: Main-thread budget on open
- **WHEN** Settings is opened while recording an Instruments trace on device in a Release build
- **THEN** no hang or microhang of 100 ms or more is recorded during the open

### Requirement: Unrelated updates do not redraw Settings
While Settings is open, ad loading and network-status changes SHALL NOT redraw the whole Settings screen. Only rows that display that state may update.

#### Scenario: Ad loads while Settings is open
- **WHEN** a native ad finishes loading in the background while Settings is on screen
- **THEN** the Settings rows are not re-rendered and scrolling stays smooth

### Requirement: Settings contents are unchanged
Settings SHALL show the same sections, rows, values and destinations as before, in the same order, for free, grace and Pro riders.

#### Scenario: Row destinations still open
- **WHEN** a rider taps App icon, Notifications, Transit maps or Feature requests
- **THEN** the same destination page as before is pushed
