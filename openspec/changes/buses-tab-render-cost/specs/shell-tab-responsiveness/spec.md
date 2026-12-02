# Spec Delta

## Purpose

Keeps the tab shell responsive: switching tabs and opening or closing Trip Details must not stall the main thread, and tabs that are not on screen must not do rendering work for state they don't display.

## ADDED Requirements

### Requirement: Tab switches stay within a main-thread budget

Switching between already-opened tabs SHALL NOT produce a hang, and the app's own code SHALL NOT take more than 100 ms of the main thread, in a Release build on a supported device, on every switch and not only the first.

#### Scenario: Repeated Routes and Buses switches

- **GIVEN** the Routes and Buses tabs have each been opened once
- **WHEN** the rider switches Routes → Buses → Routes → Buses
- **THEN** an Instruments Hangs recording reports no hang for any switch
- **AND** app code takes under 100 ms of the main thread during each switch in a Time Profiler capture

### Requirement: Trip Details open and dismiss are not slowed by other tabs

Opening or dismissing Trip Details SHALL NOT trigger rendering work in tabs that are not on screen, and SHALL NOT block the main thread for more than 100 ms beyond the sheet's own presentation.

#### Scenario: Open and dismiss with Buses mounted

- **GIVEN** the Buses tab has been opened earlier in the session and has nearby buses loaded
- **WHEN** the rider opens Trip Details from Search and then dismisses it
- **THEN** Instruments reports no hang for either the open or the dismiss, and app code takes under 100 ms of the main thread during each
- **AND** no Buses tab rendering work appears on the main thread during either

### Requirement: Off-screen tabs ignore unrelated state

A tab that is not on screen SHALL NOT re-render in response to app state it does not display (for example, tab selection or another tab's sheet). It SHALL show current data when it is next shown.

#### Scenario: Buses data current after returning

- **GIVEN** nearby buses updated while the rider was on another tab
- **WHEN** the rider returns to the Buses tab
- **THEN** the Buses tab shows the updated nearby buses without a placeholder flash

### Requirement: Union bus trips show their duration

A Union Station Bus Terminal departure with its timetable stops SHALL show its ride length, formatted like train trips. A departure without its timetable stops SHALL show no duration rather than a wrong one. Union departures stay Pro (`unionDepartures`).

#### Scenario: Union bus with its timetable

- **GIVEN** a Union bus departure whose timetable runs from Union at 10:55 to its last stop at 11:55
- **WHEN** the rider views it on the Union bus board or in Trip Details
- **THEN** its duration reads "1hr"

### Requirement: Trip Details content unchanged

Building a nearby bus's Trip Details only when it is opened SHALL produce the same trip (stops, times, delay shift, endpoints) as before this change.

#### Scenario: Open a nearby bus

- **WHEN** the rider opens a nearby bus departure from the Buses tab
- **THEN** Trip Details shows the same boarding stop, intermediate stops with times, last stop, and arrival as before this change
