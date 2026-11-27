# Spec Delta

## Purpose
Keeps UP Express airport trains easy to reach from Routes now that they no longer have a tab of their own.

## ADDED Requirements

### Requirement: Choose UP Express in Routes
The Routes line menu SHALL list UP Express after the GO train lines. Choosing it SHALL show the UP Express board, with its stations, inside Routes.

#### Scenario: Choose
- **WHEN** the rider picks UP Express from the Routes line menu
- **THEN** Routes shows UP Express stations and departures, and the menu marks UP Express as chosen

#### Scenario: Union line menu
- **WHEN** the rider opens the line menu on Union
- **THEN** UP Express is not listed

### Requirement: Return to GO trains
Choosing All lines, a GO line or a favourite route SHALL leave UP Express and show GO trains.

#### Scenario: Return
- **WHEN** UP Express is showing and the rider picks All lines
- **THEN** the GO From and To from before are shown

#### Scenario: Relaunch
- **WHEN** the app is relaunched after UP Express was showing
- **THEN** Routes opens on the GO train route

### Requirement: UP Express behaviour is kept
UP Express in Routes SHALL keep the board's existing features and access rules: live times, date picker (Pro), swipe to save (Pro), departure limits, ads for free riders, and its loading, empty and error states.

#### Scenario: Free rider changes the date
- **WHEN** a free rider taps the date on the UP Express board
- **THEN** the date-picker paywall appears

#### Scenario: Schedule fails
- **WHEN** UP Express times cannot be loaded and none are shown
- **THEN** the existing error message appears inside Routes

#### Scenario: GO controls
- **WHEN** UP Express is showing
- **THEN** the GO favourite star is hidden

### Requirement: One board refreshes at a time
Only the visible board SHALL refresh live data and control the map.

#### Scenario: Switch to UP Express
- **WHEN** UP Express replaces the GO board
- **THEN** GO live refresh stops and the map shows the UP Express corridor

#### Scenario: Leave Routes
- **WHEN** the rider moves to another tab while UP Express is showing
- **THEN** UP Express live refresh stops

### Requirement: Other ways in
In-app requests to open UP Express SHALL open Routes with UP Express chosen, and requests to open a GO route SHALL leave UP Express.

#### Scenario: Open UP Express
- **WHEN** another part of the app asks to open UP Express
- **THEN** Routes opens on the UP Express board

#### Scenario: Widget opens a GO route
- **WHEN** UP Express is showing and a widget opens a GO route
- **THEN** Routes shows that GO route
