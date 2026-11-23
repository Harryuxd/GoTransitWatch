# Spec Delta

## Purpose

Defines the train history that riders see for stations and trips, and how it behaves when the outside publisher is stale, failing, or refusing access.

## ADDED Requirements

### Requirement: Last good history outlives a failed import
The system SHALL keep serving the last successfully imported history for up to 30 days after its import, marked stale, when later imports fail.

#### Scenario: Import fails after an earlier success
- **WHEN** the publisher refuses access and the last good import is 10 days old
- **THEN** the history response is available, is marked stale, and carries its original dates

#### Scenario: Snapshot is too old
- **WHEN** the last good import is more than 30 days old
- **THEN** the history response is unavailable with empty lines and trips

### Requirement: History status explains unavailability
The history response SHALL include a coarse status of `ok`, `stale`, `refused` or `error`, plus the time of the last attempt when known, without exposing internal error text.

#### Scenario: Publisher refuses and nothing is cached
- **WHEN** the last attempt was answered with HTTP 403 and no snapshot exists
- **THEN** the response is unavailable with status `refused` and the attempt time

#### Scenario: Older client reads the response
- **WHEN** a released app version decodes a response containing the status fields
- **THEN** it behaves as it did before those fields existed

### Requirement: A refusal is respected
The system MUST identify itself honestly to the publisher, MUST NOT disguise or reroute requests to get around a refusal, and MUST wait at least 24 hours after an HTTP 403 or 429 before trying again.

#### Scenario: Publisher answers 403
- **WHEN** an import attempt receives HTTP 403
- **THEN** no further request goes to the publisher for 24 hours, whatever the rider traffic

#### Scenario: Temporary failure
- **WHEN** an attempt times out or receives a 5xx response
- **THEN** the next attempt happens no sooner than one hour later

### Requirement: Rider access is unchanged
History SHALL keep its existing Free and Pro access rules, and clients SHALL keep their existing loading, empty and stale states.

#### Scenario: History is unavailable
- **WHEN** a rider opens a screen that uses history and none is available
- **THEN** the rest of the screen still works and no made-up figures are shown
