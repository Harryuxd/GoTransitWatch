# Spec Delta

## Purpose

Let new riders follow the GO bus routes they take during onboarding, right after picking stations and lines, so the app knows their buses from the first launch.

## ADDED Requirements

### Requirement: Bus routes step in onboarding
Onboarding SHALL show a Your buses step immediately after the stations and lines step and before the notifications step. The step SHALL be available to every rider (Free and Pro).

#### Scenario: Order of steps
- **WHEN** a new rider taps Continue on the stations and lines step
- **THEN** the Your buses step is shown, and Continue on it leads to the notifications step

#### Scenario: Skipping the stations step
- **WHEN** a rider taps Skip for now on the stations and lines step
- **THEN** onboarding behaves as it does today for that skip, and the Your buses step is not forced on them

### Requirement: Choosing bus routes
The step SHALL list GO bus routes, each with its route number badge and route name (for example "40 · Hamilton / Toronto Express"), sorted by route number, with a search field that matches route number or name. Tapping a route SHALL toggle it as followed and show its selected state. Route numbers and names SHALL NOT be translated.

#### Scenario: Search by number
- **WHEN** the rider types "40"
- **THEN** route 40 is listed and routes whose number or name doesn't contain "40" are not

#### Scenario: Toggle a route
- **WHEN** the rider taps route 19 twice
- **THEN** route 19 is followed after the first tap and not followed after the second

### Requirement: Picks are the Buses tab's starred routes
Routes followed in onboarding SHALL be the same set as the starred bus numbers pinned in the Buses route menu, stored on the device. Changing either place SHALL change the other.

#### Scenario: Pinned in the Buses menu
- **WHEN** the rider follows route 40 during onboarding and later opens the Buses route menu
- **THEN** route 40 is pinned as a starred route

### Requirement: Optional step
Continue SHALL be enabled with no routes chosen, and Skip for now SHALL move to the notifications step without saving any route.

#### Scenario: No buses
- **WHEN** the rider taps Continue without choosing a route
- **THEN** the notifications step is shown and no bus route is followed

### Requirement: Route list states
While the bus route list loads, the step SHALL show placeholder rows. If the list cannot load (for example offline on first launch), the step SHALL say so, offer Try again, and keep Continue and Skip available. A search with no match SHALL say no routes match.

#### Scenario: Offline first launch
- **WHEN** the route list has never been cached and the network is unavailable
- **THEN** the step shows a can't-load message with Try again, and the rider can still continue

#### Scenario: No match
- **WHEN** the rider searches "999"
- **THEN** the step says no routes match "999"

### Requirement: Editing buses later
Settings SHALL offer a Buses entry, next to Lines and stations, that opens the same route picker so riders can change followed routes after onboarding.

#### Scenario: Unfollow from Settings
- **WHEN** the rider opens Settings › Buses and taps a followed route
- **THEN** the route is no longer followed and no longer pinned in the Buses menu
