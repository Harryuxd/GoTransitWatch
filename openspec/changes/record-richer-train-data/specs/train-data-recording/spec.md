# Spec Delta

## Purpose

Defines the extra train detail recorded from public feeds, how it is checked, and the limits on using it in figures riders see.

## ADDED Requirements

### Requirement: Early running is recorded
The system SHALL record the signed delay when a train is first seen stopped at its last observed station, and existing station figures SHALL NOT change.

#### Scenario: Train arrives early
- **WHEN** a train is first seen at its last station 120 seconds early
- **THEN** its record holds -120 as the signed delay and 0 as the existing delay

#### Scenario: Train waiting at its origin
- **WHEN** a train reads 500 seconds early while waiting to start
- **THEN** that reading never becomes the train's arrival delay

### Requirement: Early figures are all or nothing
History SHALL include early counts only when every run counted in that figure has a signed delay.

#### Scenario: Older days are in the window
- **WHEN** any counted run was recorded without a signed delay
- **THEN** the early count is absent

### Requirement: Train length
The system SHALL record the car count reported for a train that day, and SHALL treat missing or zero as unknown.

#### Scenario: Count changes during a run
- **WHEN** a train reports 12 cars and later 10
- **THEN** the day's record holds the most often reported count

### Requirement: Per-stop delays are kept
The system SHALL keep the first delay observed at each stop for every train of a completed day, apart from the daily history record, written once.

#### Scenario: A day completes
- **WHEN** the day's history is saved
- **THEN** its per-stop record is saved from the same samples and neither is rewritten

### Requirement: Platform posting times
The system SHALL record when a Union platform was first seen and each later change, with the scheduled departure, accurate to the two-minute reading cadence. A removed platform SHALL NOT count as a change.

#### Scenario: Platform posted then widened
- **WHEN** the board shows 9 at 06:24 and 9 & 10 at 06:26 for a 06:34 train
- **THEN** the record holds both with their times and the 06:34 departure

### Requirement: Cancellations need proof
A train SHALL be recorded as cancelled only when the exceptions feed flags its plain numeric trip number as cancelled in at least two readings, the train is in that day's timetable, and it was never observed running that day. Rows whose number contains a letter SHALL be ignored.

#### Scenario: Replaced variant
- **WHEN** `E6504W` is flagged cancelled and train 6504 is observed at seven stations
- **THEN** no cancellation is recorded

#### Scenario: Real cancellation
- **WHEN** `9709` is flagged cancelled in two readings, is timetabled, and is never observed
- **THEN** it is recorded as cancelled for that day

#### Scenario: Observation was down
- **WHEN** the day is unusable because nothing was observed
- **THEN** no cancellation is recorded for that day

### Requirement: Cancellations stay hidden until reviewed
Cancellation figures SHALL NOT be shown to riders in this change.

#### Scenario: History request
- **WHEN** a client requests own history
- **THEN** no cancellation count is present

### Requirement: Rider pushes come first
Recording MUST NOT delay or fail a push or existing recording, and MUST hold no rider data.

#### Scenario: Exceptions feed fails
- **WHEN** the exceptions request fails
- **THEN** pushes, history and platforms are unaffected
