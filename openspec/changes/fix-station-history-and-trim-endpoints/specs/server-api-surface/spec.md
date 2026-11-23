# Spec Delta

## Purpose

Defines which server endpoints are kept in service and prevents a deploy from being blocked by the hosting plan's function limit.

## ADDED Requirements

### Requirement: Only endpoints in use are deployed
The server SHALL deploy only endpoints that the app, the website, an operations script, the scheduler, or the owner uses.

#### Scenario: Retired assistant endpoint
- **WHEN** a client requests `/api/assistant` after this change
- **THEN** the server answers 404 and no AI provider is contacted

#### Scenario: Remaining endpoints
- **WHEN** the change is deployed
- **THEN** alert-subscriptions, announcements, closures, cron/poll, data-issues, maps-token, qa/report, scheduled-starts, sessions, station-weather, stations and stations/history answer as before

### Requirement: Function limit is checked before deploy
The project SHALL fail an automated check when the server defines more than 12 deployable functions.

#### Scenario: A thirteenth function is added
- **WHEN** the server tests run with 13 function files
- **THEN** a test fails and names the limit
