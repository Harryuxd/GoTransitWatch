# Spec Delta

## Purpose
Lets riders see buses near them and keep their bus trips.

## ADDED Requirements

### Requirement: Closest buses
With location allowed and no trip chosen, Buses SHALL list upcoming GO buses at the closest stops and fill From with the closest stop.

#### Scenario: Open Buses near a stop
- **WHEN** the rider opens Buses with no saved trip
- **THEN** nearby buses are listed, closest stop first, and From names the closest stop

#### Scenario: Location off
- **WHEN** location is denied
- **THEN** the rider is offered iOS Settings and can still choose stops

#### Scenario: Trip already chosen
- **WHEN** a saved trip doesn't use the closest stop
- **THEN** the closest stop is offered without replacing From

### Requirement: Favourite bus trips
A rider with Pro SHALL be able to save a stop pair and reopen it from the bus menu.

#### Scenario: Save
- **WHEN** the rider taps the star
- **THEN** the pair is listed under Favourite Routes in the bus menu
