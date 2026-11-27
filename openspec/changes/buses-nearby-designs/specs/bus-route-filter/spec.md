# Spec Delta

## Purpose
Lets riders narrow the Buses board to one bus number.

## ADDED Requirements

### Requirement: Filter by bus number
Buses SHALL offer an "All buses" menu listing every GO bus number in a GO-logo capsule of its route colour. Choosing one SHALL show only that bus and its variants between the chosen stops.

#### Scenario: Choose a bus
- **WHEN** the rider chooses 21
- **THEN** only trips using route 21 or its variants are listed

#### Scenario: Bus does not serve the pair
- **WHEN** the chosen bus has no trips between the stops
- **THEN** the rider is told to choose another bus or show all buses

### Requirement: Menu stays put
The open menu SHALL keep its scroll position while the board refreshes.

#### Scenario: Refresh behind the menu
- **WHEN** the board refreshes while the rider has scrolled the menu
- **THEN** the menu stays open at the same position
