# Spec Delta

## Purpose

The Union tab shows trains leaving Union Station and buses leaving Union Station Bus Terminal, including the live boarding zone and gate.

## ADDED Requirements

### Requirement: Trains and Buses replace Arrivals
The Union tab SHALL offer a Trains / Buses switch under the Union title. It MUST NOT offer Departures or Arrivals on that switch. Trains SHALL be the selection when the tab opens.

#### Scenario: Tab opens on trains
- **WHEN** a rider with access opens the Union tab
- **THEN** the board shows train departures and the switch shows Trains selected

#### Scenario: Arrivals is gone
- **WHEN** the rider looks at the switch under the Union title
- **THEN** the only choices are Trains and Buses

### Requirement: Train board stays a departure board
While Trains is selected, the Union tab SHALL show train departures from Union Station, the GO line menu including All lines, and the service-date calendar, with the same Pro rules those controls already use.

#### Scenario: Line filter on trains
- **WHEN** the rider is on Trains and chooses one GO line
- **THEN** the board shows only departures on that line

#### Scenario: Another service day
- **WHEN** the rider is on Trains and has access to the date picker and picks another service day
- **THEN** the board shows that day's train departures

### Requirement: Bus board is live Union terminal departures
While Buses is selected, the Union tab SHALL show upcoming bus departures from Union Station Bus Terminal using GO's departure board, including a zone and a gate when that board provides them. It MUST NOT use the Open Data next-service platform fields as the source of the zone or gate.

#### Scenario: Upcoming buses
- **WHEN** the rider switches to Buses and GO has upcoming buses
- **THEN** each row shows the bus route, destination, and scheduled departure time

#### Scenario: Feed fails
- **WHEN** the rider switches to Buses and the departure board cannot be loaded
- **THEN** the tab shows an error and a way to try again, and the train board is left unchanged

### Requirement: Zone and gate appear when posted
A bus row SHALL show the zone when the departure board includes one, and SHALL show the gate when the departure board includes one. A blank zone or gate MUST NOT be shown as a placeholder.

#### Scenario: Zone without a gate
- **WHEN** a bus has zone A and no gate
- **THEN** the row shows Zone A and does not show a gate

#### Scenario: Zone and gate
- **WHEN** a bus has zone D and gate 13
- **THEN** the row shows Zone D and Gate 13

### Requirement: Bus routes replace All lines
While Buses is selected, the line menu SHALL list the bus routes on the current bus board and an all-routes choice. Choosing a route MUST keep only buses whose route number matches that choice, using the same number matching as the Buses tab. Switching between Trains and Buses MUST NOT carry the previous filter across.

#### Scenario: All buses
- **WHEN** the rider is on Buses and the all-routes choice is selected
- **THEN** every upcoming bus on the board is shown

#### Scenario: One route
- **WHEN** the rider chooses route 21
- **THEN** the board shows route 21 buses, including lettered variants such as 21A, and hides other routes

#### Scenario: Filter resets on switch
- **WHEN** the rider filters trains to one line and then switches to Buses
- **THEN** the bus board starts on all routes

### Requirement: Calendar is trains only
The service-date calendar SHALL be available on Trains and MUST NOT be shown on Buses. The bus board SHALL show the live upcoming departures only.

#### Scenario: Calendar hides on buses
- **WHEN** the rider switches from Trains to Buses
- **THEN** the calendar control is not shown

#### Scenario: Train date is restored
- **WHEN** the rider had selected another service day, switches to Buses, and switches back to Trains
- **THEN** the train board returns to that selected service day

### Requirement: Union access stays one Pro gate
Trains, Buses, zones, and gates on the Union tab SHALL use the existing Union departures access. They MUST NOT add a separate purchase. A rider without that access MUST NOT open the Union tab.

#### Scenario: Locked tab
- **WHEN** a rider without Union departures access selects the Union tab
- **THEN** the paywall is shown and the tab does not open

#### Scenario: Unlocked rider sees the zone
- **WHEN** a rider with Union departures access opens Buses and a bus has a zone
- **THEN** the zone is visible without a further purchase

### Requirement: Bus board states
The bus board SHALL show a loading state while the first load is in progress, an empty state when GO returns no upcoming buses, and the last successful rows while a later refresh fails.

#### Scenario: First load
- **WHEN** the rider switches to Buses and the board has not loaded yet
- **THEN** a loading state is shown instead of an empty board

#### Scenario: No buses
- **WHEN** the departure board returns no upcoming buses
- **THEN** the tab shows an empty state that says there are no upcoming buses

#### Scenario: Refresh fails after a good load
- **WHEN** a later refresh fails and the board already has rows
- **THEN** those rows stay visible

### Requirement: Labels stay translatable
The Trains and Buses switch, the all-routes label, Zone, and Gate SHALL be translated UI chrome. Station names, GO line names, bus route numbers, and the words GO Transit MUST NOT be translated.

#### Scenario: French chrome
- **WHEN** the app language is French (Canada)
- **THEN** the switch and zone and gate labels use the French strings, and Union Station Bus Terminal stays untranslated
