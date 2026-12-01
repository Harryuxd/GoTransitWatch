# Spec Delta

## Purpose

Let riders narrow the Service alerts sheet to the trains, buses, GO line or favourites they care about, so their alerts aren't buried among every alert GO posts.

## ADDED Requirements

### Requirement: Filter bar on the Service alerts sheet
The Service alerts sheet SHALL show a filter bar above the alert list with a mode choice (All, Trains, Buses), a GO line choice and a My favourites toggle. The filters SHALL be available to every rider (Free and Pro). The selected filters SHALL combine: an alert is listed only when it passes every active filter.

#### Scenario: Default view
- **WHEN** a rider opens the Service alerts sheet
- **THEN** the mode is All, no line is selected, My favourites is off, and every alert and planned closure is listed as before

#### Scenario: Combined filters
- **WHEN** the rider selects Trains, the Kitchener line and My favourites
- **THEN** only train alerts on the Kitchener line that also touch one of the rider's followed lines, stations or bus routes are listed

### Requirement: Filters reset when the sheet opens
The filters SHALL reset to All, no line and My favourites off each time the sheet is opened, so a filter chosen earlier never hides a new alert.

#### Scenario: Reopening the sheet
- **WHEN** the rider filtered to Buses, closed the sheet and opens it again
- **THEN** the sheet shows All with no filters

### Requirement: Train and bus classification
An alert SHALL count as a train alert when it names a GO train line (by GO's line tag or by line name in its text) or lists a GO train station. It SHALL count as a bus alert when GO tags it with a bus route number or its title names a bus route. An alert that is both SHALL appear under Trains and under Buses. An alert that is neither SHALL appear only under All.

#### Scenario: Bus delay
- **WHEN** GO posts "Bus delay – Route 19" tagged with route 19
- **THEN** it appears under Buses and All, not under Trains

#### Scenario: Line alert that mentions buses
- **WHEN** GO posts "Bus route modified – Stouffville Santa Claus Parade" tagged with the Stouffville line
- **THEN** it appears under Trains (and the Stouffville line), Buses and All

#### Scenario: Untagged general notice
- **WHEN** an alert names no line, station or route (for example "Temporary stop closures" with no tags)
- **THEN** it appears only under All

### Requirement: GO line filter
The line choice SHALL offer the GO train lines and UP Express, labelled with their untranslated names and line colours. It SHALL be shown when the mode is All or Trains and hidden when the mode is Buses. Selecting a line SHALL list only alerts and planned closures on that line. Switching to Buses SHALL clear the line choice.

#### Scenario: One line
- **WHEN** the rider selects Lakeshore West
- **THEN** only alerts naming Lakeshore West and Lakeshore West planned closures are listed

#### Scenario: Switching to Buses
- **WHEN** the rider has Kitchener selected and switches the mode to Buses
- **THEN** the line choice is hidden and cleared, and bus alerts are listed

### Requirement: My favourites filter
My favourites SHALL keep only alerts that touch a line, station or bus route the rider follows, and planned closures on a followed line. When the rider follows nothing, turning it on SHALL show an empty state that offers a way to choose favourites.

#### Scenario: Followed station
- **WHEN** the rider follows Danforth and turns on My favourites
- **THEN** a Danforth elevator alert is listed and a Route 40 bus delay is not

#### Scenario: Nothing followed
- **WHEN** the rider follows no lines, stations or bus routes and turns on My favourites
- **THEN** the sheet says they aren't following anything yet and offers to choose favourites

### Requirement: Planned closures follow the filters
The planned closures section SHALL apply the same mode, line and favourites filters as alerts, treating each closure as a train alert on its line. Under Buses it SHALL be hidden.

#### Scenario: Buses hides closures
- **WHEN** the rider selects Buses
- **THEN** the planned closures section is not shown

### Requirement: Empty and loading states per filter
While alerts are loading, the sheet SHALL show its existing loading rows with the filter bar visible. When the active filters match nothing, the sheet SHALL say so for that filter (for example "No Kitchener alerts right now") and offer a control that clears the filters. A load error SHALL keep the existing error state.

#### Scenario: No matching alerts
- **WHEN** the rider selects the Milton line and no Milton alert or closure is active
- **THEN** the sheet shows "No Milton alerts right now" with a Show all alerts control

### Requirement: Unread state is unaffected
Filtering SHALL NOT mark hidden alerts as read and SHALL NOT change the unread alert count.

#### Scenario: Hidden unread alert
- **WHEN** a new bus alert arrives while the rider is viewing Trains
- **THEN** the unread count still includes it
