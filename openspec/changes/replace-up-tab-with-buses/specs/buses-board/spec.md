# Spec Delta

## Purpose
Gives bus riders a dedicated tab to see upcoming GO bus trips between two stops, free of charge and supported by ads in the list.

## ADDED Requirements

### Requirement: Buses tab position
The iPhone and side-panel tab bar SHALL show Routes, My Trips, Union, Buses and Search, in that order, with no UP Express tab.

#### Scenario: Tab bar
- **WHEN** the rider opens the app
- **THEN** Buses is the fourth tab and no UP Express tab is shown

### Requirement: Choose bus stops
The Buses tab SHALL let the rider choose a From and a To from bus stops and terminals by typing, and swap them.

#### Scenario: First visit
- **WHEN** the rider opens Buses with no remembered pair
- **THEN** both fields are empty and a prompt asks them to choose stops, and no schedule is requested

#### Scenario: Same stop chosen twice
- **WHEN** the rider picks the same stop for From and To
- **THEN** the board asks for different stops and requests no schedule

#### Scenario: Swap
- **WHEN** the rider swaps the two stops
- **THEN** the board reloads for the opposite direction

### Requirement: Remember the bus pair
The Buses tab SHALL remember the last chosen pair across launches, separately from the Routes pair.

#### Scenario: Relaunch
- **WHEN** the rider chose a pair and reopens the app
- **THEN** Buses shows that pair and Routes still shows its own train pair

#### Scenario: Stop no longer exists
- **WHEN** a remembered stop is missing from the stop list
- **THEN** that field is empty and the rider is asked to choose again

### Requirement: Bus trips only
The board SHALL list upcoming trips that include a bus, in departure order, and SHALL NOT list trips made only of trains.

#### Scenario: Pair also served by train
- **WHEN** both a direct train and a bus connect the chosen stops
- **THEN** only the trip that includes a bus is listed

#### Scenario: Connection
- **WHEN** a trip combines a bus and a train
- **THEN** it is listed with its transfer shown

### Requirement: Board states
The board SHALL show a distinct state for loading, no trips, error and offline.

#### Scenario: Loading
- **WHEN** a schedule is loading and no trips are shown yet
- **THEN** placeholder rows appear

#### Scenario: No trips left today
- **WHEN** there are no more trips today and a later service day has some
- **THEN** the board says so and offers to show that day

#### Scenario: No trips
- **WHEN** no bus trips connect the pair
- **THEN** the board says no buses were found and suggests choosing other stops

#### Scenario: Error
- **WHEN** the schedule cannot be loaded and nothing is saved
- **THEN** an error message appears and pulling down retries

#### Scenario: Offline
- **WHEN** the device is offline and a saved schedule exists
- **THEN** the saved trips appear with the time they were saved

### Requirement: Free schedules
Free and Pro riders SHALL both get the full bus schedule, including other days, with no departure cap, Pro teaser or paywall for viewing it.

#### Scenario: Free rider after the preview ends
- **WHEN** a free rider opens Buses and chooses another date
- **THEN** every trip for that date is available and no paywall appears

#### Scenario: Departure cap returns elsewhere
- **WHEN** the two-departure free preview is turned on for Routes
- **THEN** Buses still lists every trip

### Requirement: Pro actions stay Pro
Saving a trip, reminders and tracking SHALL keep their existing Free and Pro rules on Buses.

#### Scenario: Free rider saves a bus trip
- **WHEN** a free rider tries to save a trip from Buses
- **THEN** the saved-trips paywall appears

### Requirement: Ads in the list
Free riders SHALL see ads between bus rows with the same spacing as other departure lists. Pro riders and riders in the free preview SHALL see none.

#### Scenario: Free rider
- **WHEN** a free rider views a loaded board and ads are available
- **THEN** ads appear between rows and are labelled as ads

#### Scenario: No ad available
- **WHEN** no ad is loaded
- **THEN** no empty row appears

#### Scenario: Pro rider
- **WHEN** a Pro rider views the board
- **THEN** no ads appear

### Requirement: Usage tracking without locations
With analytics allowed, the app SHALL record Buses visits, pair choices and trip opens, and SHALL NOT send stop names, stop codes or search text.

#### Scenario: Choosing a pair
- **WHEN** the rider completes a From and To pair
- **THEN** one event is recorded without identifying either stop

#### Scenario: Replay
- **WHEN** a session replay is recorded on Buses
- **THEN** the chosen stops, stop search and map around the corridor are hidden

#### Scenario: Opted out
- **WHEN** the rider has turned analytics off
- **THEN** nothing is recorded
