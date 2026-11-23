# Spec Delta

## Purpose

Defines how the service builds train punctuality and Union platform history from the public Metrolinx feed, and when riders are shown it.

## ADDED Requirements

### Requirement: Completed days are kept
The system SHALL keep a per-train record of every completed service day it observed, covering GO rail lines only, and SHALL NOT rewrite a record once saved except for the one-time backfill.

#### Scenario: A day ends
- **WHEN** a service day with observations has ended
- **THEN** each observed train has its last-observed delay, highest delay, line, start time and number of stations seen

#### Scenario: Collection was down
- **WHEN** trains were scheduled but none were observed
- **THEN** the day is marked unusable, a warning is logged, and it adds nothing to any figure

### Requirement: Missing data is never counted as on time
A train with no usable observation SHALL be left out of every figure. Cancelled and early counts SHALL be reported as unknown rather than zero.

#### Scenario: Train not observed
- **WHEN** a scheduled train was never observed on a day
- **THEN** it is neither timed, on time, late nor cancelled

#### Scenario: Feed does not give early running
- **WHEN** a client reads own-history figures
- **THEN** early and cancelled counts are absent and the client hides them

### Requirement: Union platform history
The system SHALL record the last platform posted for each train on the Union departures board, at no more than one board request every two minutes, and SHALL NOT present it as today's platform.

#### Scenario: Platform changes before departure
- **WHEN** the board shows 9 and later 9 & 10 for a train
- **THEN** the day's record holds 9 & 10

#### Scenario: Board has no platform
- **WHEN** no platform was posted for a train that day
- **THEN** the day adds no platform observation

### Requirement: Own history is an honest fallback
When a client accepts it, the history response SHALL use own records if the publisher's import is not current and at least five usable days exist in the last 30. One response SHALL use a single source, name it, and state the period and day count.

#### Scenario: Publisher refuses
- **WHEN** the publisher's import is not current and eight usable days exist
- **THEN** the response is available, names Metrolinx observations and reports eight days

#### Scenario: Too few days
- **WHEN** only four usable days exist and no publisher snapshot is usable
- **THEN** the response is unavailable

#### Scenario: Publisher is current
- **WHEN** the publisher's import is current
- **THEN** the response uses the publisher only

#### Scenario: Older client
- **WHEN** a request does not say it accepts own history
- **THEN** it gets the same response as before this change

### Requirement: Riders see the right source
The app and website SHALL credit the source used, show how many days it covers, and keep their loading, empty, stale and error states and their Free and Pro access.

#### Scenario: Own history on a station screen
- **WHEN** own history covering eight days is shown
- **THEN** the credit says Metrolinx GO feed and eight days, in the rider's language, and does not credit data.gotrain.cc

### Requirement: Rider pushes come first
Recording history MUST NOT delay or fail a Live Activity or alert push, and MUST hold no rider data.

#### Scenario: History storage fails
- **WHEN** recording throws an error
- **THEN** the poll still sends its pushes and returns success
