# Spec Delta

## Purpose
Keeps bus Live Activities readable at a glance: the Lock Screen shows the whole leave time, and the Dynamic Island never shows an empty gate.

## ADDED Requirements

### Requirement: Full leave time on the Lock Screen
The bus card SHALL show the time until departure in full, without cutting it off, beside the arrival time.

#### Scenario: More than an hour away
- **WHEN** a bus leaves in 1 hour 58 minutes
- **THEN** the card shows both units in short form and nothing is cut off

#### Scenario: Under an hour
- **WHEN** a bus leaves in 35 minutes
- **THEN** the card shows the minutes in full

#### Scenario: Between updates
- **WHEN** no update arrives for several minutes
- **THEN** the countdown keeps ticking

### Requirement: Time left when the gate is unknown
Before a bus leaves, the compact Dynamic Island's trailing side SHALL show the gate when it is known and the time to departure when it is not.

#### Scenario: Gate unknown
- **WHEN** no gate is published for the bus
- **THEN** the trailing side shows the time left and no gate placeholder

#### Scenario: Gate known
- **WHEN** a gate is published
- **THEN** the trailing side shows the gate

#### Scenario: Time already on the leading side
- **WHEN** the gate is unknown and the leading side already shows the countdown
- **THEN** the trailing side shows the bus route instead of repeating the time

### Requirement: Trains and access unchanged
Train Live Activities SHALL keep their current layout, and starting any Live Activity SHALL keep its existing Pro rules.

#### Scenario: Train before departure
- **WHEN** a train Live Activity is shown before departure
- **THEN** the trailing side still shows the platform
