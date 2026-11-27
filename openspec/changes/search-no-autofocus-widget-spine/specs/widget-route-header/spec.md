# Spec Delta

## Purpose

Defines how Home Screen widgets label the route they show, keeping the stacked From / To layout visually consistent with the app's stop spine.

## ADDED Requirements

### Requirement: Stacked header uses a stop spine
When a widget's route title is too long for one line and the header stacks From over To, the header SHALL draw a vertical two-stop spine to the left of the names instead of an arrow: a rail joining one dot beside From and one dot beside To. Applies to the Routes and My Trips widgets in every size (Pro feature).

#### Scenario: Long route on the small Routes widget
- **WHEN** the small Routes widget shows a route whose title does not fit on one line
- **THEN** From and To are stacked with a spine on the left, and no arrow is shown

#### Scenario: Long route on the small My Trips widget
- **WHEN** the small My Trips widget shows a trip whose route title does not fit on one line
- **THEN** From and To are stacked with a spine on the left, and no arrow is shown

#### Scenario: Short route
- **WHEN** the route title fits on one line
- **THEN** the header shows the single-line title with no spine

### Requirement: Spine uses the line colour
The spine rail SHALL use the colour of the GO line for the shown departure or trip. When no line is known (for example a bus or an unrecognised code), it SHALL fall back to the app's GO green.

#### Scenario: Train on a known line
- **WHEN** the next departure is a Lakeshore West train
- **THEN** the rail is drawn in Lakeshore West's line colour

#### Scenario: No known line
- **WHEN** the widget has no departure or the line code is not a GO train line
- **THEN** the rail is drawn in GO green

### Requirement: Spine is decorative for accessibility
The spine SHALL be hidden from VoiceOver. The header SHALL still read the From and To stop names in order.

#### Scenario: VoiceOver on a stacked header
- **WHEN** VoiceOver reads a stacked widget header
- **THEN** it reads the From name then the To name, with no extra element for the spine
