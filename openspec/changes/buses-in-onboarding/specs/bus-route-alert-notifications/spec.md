# Spec Delta

## Purpose

Notify riders when GO posts a service alert for a bus route they follow, the same way followed lines and stations are notified today.

## ADDED Requirements

### Requirement: Followed bus routes receive alert notifications
When service alerts are on and notifications are allowed, a rider SHALL be notified of a new GO service alert tagged with a bus route they follow. Each alert SHALL be notified at most once, under the same once-per-alert rule as line and station alerts. This SHALL be available to every rider (Free and Pro).

#### Scenario: Route delay
- **WHEN** the rider follows route 19 and GO posts "Bus delay – Route 19" tagged with route 19
- **THEN** the rider gets one notification for it

#### Scenario: Route not followed
- **WHEN** the rider follows route 19 only and GO posts a Route 40 delay
- **THEN** the rider is not notified

#### Scenario: Already notified
- **WHEN** the Route 19 alert is still active on the next poll
- **THEN** no second notification is sent

### Requirement: Bus routes in the alert subscription
The app SHALL include the rider's followed bus route numbers in its alert subscription and resync when they change. A rider following only bus routes (no lines or stations) SHALL still have an active subscription. The server SHALL accept subscriptions without the field (older app versions) and treat them as following no bus routes.

#### Scenario: Buses only
- **WHEN** a rider follows route 40 and no lines or stations
- **THEN** their subscription is active and route 40 alerts reach them

#### Scenario: Older app
- **WHEN** an app version without bus routes registers a subscription
- **THEN** the server accepts it and line and station alerts work as before

### Requirement: Matching uses GO's route tags
A bus route alert SHALL match a followed route when GO tags the alert with that route number. Route numbers SHALL compare without leading zeros or letter-case differences (route "019" matches "19"; "16A" matches "16a").

#### Scenario: Tag format
- **WHEN** GO tags an alert with route "019" and the rider follows "19"
- **THEN** the alert matches

### Requirement: Notification title for bus alerts
A single bus route alert SHALL keep the existing scope label rule, so its title starts with the route label (for example "[Route 41] Temporary stop closures") unless GO's title already names the route.

#### Scenario: Title already names the route
- **WHEN** GO's title is "Bus delay – Route 19" and the alert is tagged only with route 19
- **THEN** the notification title is GO's title with no added label
