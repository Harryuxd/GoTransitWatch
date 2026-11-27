# Spec Delta

## Purpose

Defines what the small-family Live Activity card (CarPlay Dashboard and Apple Watch Smart Stack) shows a Pro rider tracking a GO train, so the card stays glanceable while driving or arriving.

## ADDED Requirements

### Requirement: Arrival card platform chip uses a text label
When the arrival card ("Arriving at <station>" or "Arrived at <station>") shows a destination platform, the chip SHALL read "Platform <value>" as localized text, with no vehicle icon. This is Pro-only, as part of Live Activities and platform numbers.

#### Scenario: Arrived with a single known platform
- **WHEN** a tracked train has arrived at the rider's destination and Metrolinx reports destination platform 2
- **THEN** the CarPlay card shows "Arrived at <destination>" with a chip reading "Platform 2" and no train icon

#### Scenario: Arriving with a known platform
- **WHEN** a tracked train is arriving at the rider's destination and Metrolinx reports destination platform 5
- **THEN** the chip under "Arriving at <destination>" reads "Platform 5" and no train icon

#### Scenario: Two platforms reported
- **WHEN** the destination platform is reported as two platforms (for example 2 and 3)
- **THEN** the chip reads "Platform 2/3"

#### Scenario: Localized label
- **WHEN** the device language is one of the supported Ontario locales (for example fr-CA)
- **THEN** the word "Platform" is localized (for example "Quai 2") and the platform number is unchanged

### Requirement: Arrival platform chip hidden without a platform
The arrival card SHALL NOT show a platform chip when no destination platform is known, and SHALL NOT show placeholder text.

#### Scenario: Platform not yet published
- **WHEN** the train is arriving or has arrived and Metrolinx has not published a destination platform
- **THEN** the card shows only the "Arriving at" / "Arrived at" headline, with no chip and no "Platform --" placeholder

### Requirement: Arrival platform chip fits the Dashboard slot
The chip SHALL stay on one line inside the card at CarPlay Dashboard and Watch Smart Stack sizes, in every supported locale, and SHALL NOT push the headline out of view.

#### Scenario: Longest localized label
- **WHEN** the label renders in the longest supported locale with a two-platform value
- **THEN** the chip stays on one line, the text shrinks to fit rather than truncating the number, and the headline stays fully visible

### Requirement: Arrival platform chip accessibility
VoiceOver SHALL announce the arrival card as the headline followed by "Platform <value>", without reading the platform twice.

#### Scenario: VoiceOver on arrived card
- **WHEN** VoiceOver focuses the arrival card with platform 2 known
- **THEN** it reads "Arrived at <destination>, Platform 2" once
