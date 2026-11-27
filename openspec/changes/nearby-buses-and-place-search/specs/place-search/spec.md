# Spec Delta

## Purpose
Lets riders search addresses and places, not only GO stops.

## ADDED Requirements

### Requirement: Places in Search
Search SHALL list Apple Maps matches within GO's area under GO's own results, without sending the rider's location.

#### Scenario: Address
- **WHEN** the rider types "20 Stokes Rd"
- **THEN** matching addresses in GO's area are listed

#### Scenario: Plan to a place
- **WHEN** the rider chooses a place as an end of a trip
- **THEN** trips use its best GO stop and results say which stop and how far it is

### Requirement: Trial design
Debug builds SHALL offer the new Search design in Developer settings; release builds SHALL keep the current design.

#### Scenario: Switch
- **WHEN** New Search design is turned on
- **THEN** Search shows one field that becomes From and To, with favourites, recents, stops and places in one list
