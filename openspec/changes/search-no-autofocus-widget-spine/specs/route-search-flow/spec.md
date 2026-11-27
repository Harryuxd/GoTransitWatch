# Spec Delta

## Purpose

Defines how the Search tab's Add Route flow accepts rider input, so the keyboard only appears when the rider chooses to type.

## ADDED Requirements

### Requirement: Search field does not focus itself
The Search tab's search field SHALL NOT take keyboard focus on its own. This applies when the tab opens and whenever the flow moves to another step (line number, From, To). The keyboard SHALL appear only after the rider taps the field. Applies to Pro and grace riders; free riders already never autofocus.

#### Scenario: Opening the Search tab
- **WHEN** a Pro rider opens the Search tab
- **THEN** the search field is shown without focus and no keyboard is raised

#### Scenario: Moving to the next step
- **WHEN** a Pro rider picks a line and the flow advances to the From step
- **THEN** the From field is shown without focus and no keyboard is raised

#### Scenario: Rider taps the field
- **WHEN** a Pro rider taps the search field on any step
- **THEN** the field takes focus and the keyboard appears

### Requirement: Free riders are gated on tap
For riders without the trip planner entitlement, tapping the Search tab's search field SHALL dismiss focus and present the Pro paywall, as it does today.

#### Scenario: Free rider taps the field
- **WHEN** a free rider past the grace period taps the search field
- **THEN** the field loses focus and the Pro paywall is presented

### Requirement: Stop picker keeps autofocus
The From/To stop search sheet opened from the Routes tab SHALL continue to focus its field automatically after it is presented.

#### Scenario: Opening the stop picker
- **WHEN** a rider taps From or To on the Routes tab
- **THEN** the stop search sheet opens with its field focused and the keyboard raised
