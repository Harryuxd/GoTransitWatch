# Spec Delta

## Purpose

Defines how Trip Details opens from any trip list (Search, Routes, My Trips, Union). The sheet must respond on the tap and fill in progressively, never freezing the app while its data loads.

## ADDED Requirements

### Requirement: Trip Details presents on the tap
When a rider taps a trip row, Trip Details SHALL begin presenting within 100 ms on a supported device, whatever the trip's mode or leg count. Opening Trip Details SHALL NOT block the main thread long enough for iOS to report a hang (250 ms or more). This applies to free and Pro riders alike; Trip Details is not gated.

#### Scenario: Opening a three-bus itinerary from Search
- **WHEN** a rider taps a 15 > 41 > 31B itinerary from Brantford Bus Terminal in Search results
- **THEN** the Trip Details sheet starts sliding up within 100 ms
- **AND** iOS reports no hang

#### Scenario: Opening while a search is still loading
- **WHEN** a rider taps a trip row while the rest of the day's results are still loading
- **THEN** Trip Details presents within 100 ms and the search keeps loading in the background

### Requirement: Known trip facts render in the first frame
Trip Details' first frame SHALL show what the tapped row already knows: from and to names, the trip date, departure and arrival times, line badges, duration and the departure status headline. These facts SHALL NOT wait on any network request.

#### Scenario: First frame content
- **WHEN** Trip Details presents for a trip
- **THEN** the header, the stats row and the status card are visible with the row's values in the first frame

### Requirement: Slower sections fill in behind skeletons
Sections that need extra data SHALL show a skeleton placeholder of similar height until their data is ready, then replace it without moving the content above. These sections are the journey map, the stop and leg list, live position, coach consist, alerts, fares and alternates. A section whose data fails SHALL show its own error or empty state without affecting other sections.

#### Scenario: Journey map loading
- **WHEN** Trip Details opens for a bus itinerary whose road shapes are not yet cached
- **THEN** a map-sized skeleton shows in the map's place until the shapes are ready, then the map replaces it

#### Scenario: A section fails
- **WHEN** the fare lookup fails
- **THEN** the fare row shows its unavailable state and every other section still loads

### Requirement: Search keeps the trip tappable while working
While Search is loading or refreshing results, trip rows already on screen SHALL stay responsive to taps. Search processing SHALL NOT occupy the main thread for more than 50 ms at a time.

#### Scenario: Tap during a slow search
- **WHEN** a search is still processing a full-day sweep and the rider taps the first row
- **THEN** the tap registers immediately and Trip Details opens
