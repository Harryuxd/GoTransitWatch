# Spec Delta

## Purpose

Defines how GO service alerts that match a rider's favourite lines or stations are titled as notifications, so a rider can tell from the banner which station or line an alert is about.

## ADDED Requirements

### Requirement: Scope label prefix on favourite alert titles
A favourite service-alert notification SHALL start its title with a scope label in square brackets, followed by a space and the alert's own title. The label names the station or line the alert covers, worked out from the alert's own stop and line data. This feature is Free.

#### Scenario: Station alert gets a station label
- **GIVEN** a rider follows Danforth
- **WHEN** an alert titled "Elevator closures" that lists only stop DA is delivered
- **THEN** the notification title is "[Danforth] Elevator closures"

#### Scenario: Alert detail is unchanged
- **WHEN** the rider opens the alert from the notification
- **THEN** the alert detail shows GO's original title with no label

### Requirement: Line label when the alert lists no stops
When an alert lists no stops, the label SHALL be the display name of a line the alert is tagged with. When the alert is tagged with several lines, a line the rider follows SHALL be chosen first; otherwise the first tagged train line is used.

#### Scenario: Line-wide alert on a followed line
- **GIVEN** a rider follows Lakeshore East
- **WHEN** an alert tagged LE with no stops, titled "Nov. 28-29: Service adjustments", is delivered
- **THEN** the title is "[Lakeshore East] Nov. 28-29: Service adjustments"

#### Scenario: Multi-line alert prefers the followed line
- **GIVEN** a rider follows Lakeshore East
- **WHEN** an alert tagged LE and ST with no stops is delivered
- **THEN** the label is "[Lakeshore East]"

#### Scenario: Alert reached the rider only through its text
- **GIVEN** a rider follows Lakeshore East only
- **WHEN** an alert tagged ST with no stops, whose body mentions Lakeshore East, is delivered
- **THEN** the label is "[Stouffville]", not "[Lakeshore East]"

### Requirement: Station label when the alert lists one stop
When an alert lists exactly one stop and that stop is a GO station, the label SHALL be that station's short name, whether or not the rider follows it.

#### Scenario: Station the rider does not follow
- **GIVEN** a rider follows Lakeshore East and not Pickering
- **WHEN** an alert tagged LE that lists only PIN is delivered
- **THEN** the label is "[Pickering]"

### Requirement: Station and count label when the alert lists several stops
When an alert lists two or more GO stations, the label SHALL name one station followed by "+N", where N is the number of other listed stops. A station the rider follows SHALL be named first, picked in the rider's own favourites order; otherwise the first listed stop is named.

#### Scenario: Partial-line closure including a followed station
- **GIVEN** a rider follows Danforth, Oshawa and Union, in that order
- **WHEN** an alert lists DA, SC, EG, GU and RO
- **THEN** the label is "[Danforth +4]"

#### Scenario: Several followed stations listed
- **GIVEN** a rider follows Danforth, Oshawa and Union, in that order
- **WHEN** an alert lists UN and OS
- **THEN** the label is "[Oshawa +1]"

#### Scenario: No followed station listed
- **GIVEN** a rider follows Lakeshore East only
- **WHEN** an alert lists AJ and WH
- **THEN** the label is "[Ajax +1]"

### Requirement: Short station names in labels
Station labels SHALL use a short passenger name rather than the full catalogue name, for example "Union" for Union Station and "Oshawa" for Durham College Oshawa. A station with no short form uses its catalogue name.

#### Scenario: Long catalogue name is shortened
- **WHEN** an alert lists only OS
- **THEN** the label is "[Oshawa]"

### Requirement: Bus alerts use the route
When an alert's stops are not GO stations (for example numbered bus stops) or the alert is tagged only with bus routes, the label SHALL name the route instead of a stop, using the same "+N" form when several routes are tagged.

#### Scenario: Bus stop relocation
- **WHEN** an alert tagged with routes 41 and 94 that lists bus stop 00726 is delivered
- **THEN** the label names route 41 with "+1" (in English, "[Route 41 +1]")

### Requirement: No label when the title already names the place
When the alert's title already contains the station or line name the label would show (ignoring case and a trailing "GO" or "Station"), the title SHALL be sent without a label.

#### Scenario: Title names the station
- **WHEN** an alert listing only DI is titled "Update - Dixie GO - Public washrooms unavailable"
- **THEN** the title is sent unchanged

#### Scenario: Title names the line
- **WHEN** an alert tagged LE with no stops is titled "Lakeshore East Service Adjustments Nov. 28-29"
- **THEN** the title is sent unchanged

### Requirement: No label when no scope can be determined
When the alert has no usable stop and no tagged line or route, the title SHALL be sent unchanged rather than with an empty or guessed label.

#### Scenario: Alert with no stops or lines
- **WHEN** an alert with no stops and no lines reaches a rider through its text alone
- **THEN** the title is sent unchanged

### Requirement: Batch notifications share a label only when all alerts agree
When several new alerts are combined into one notification, the batch title SHALL carry a label only when every alert in the batch would get the same label. Otherwise the batch title is sent without a label.

#### Scenario: All alerts at one station
- **WHEN** two new alerts that each list only DA are batched
- **THEN** the title is "[Danforth] 2 service alerts"

#### Scenario: Alerts at different places
- **WHEN** an alert listing DA and an alert listing PIN are batched
- **THEN** the title is "2 service alerts"

### Requirement: Same label on every delivery path
The label SHALL be identical whether the alert comes from the server push or from the app's on-device fallback notifier, for the same alert, favourites and language.

#### Scenario: Fallback before remote delivery is set up
- **GIVEN** remote alert delivery is not yet active for a device
- **WHEN** the app's fallback notifier delivers the Danforth "Elevator closures" alert
- **THEN** the title is "[Danforth] Elevator closures", matching the server push

### Requirement: Localized label template with untranslated names
The label's brackets, "+N" count and the word for "Route" SHALL follow the rider's notification language. Station names, line names and route numbers SHALL never be translated.

#### Scenario: French rider
- **GIVEN** a rider whose notification language is fr-CA
- **WHEN** the Danforth "+4" alert is delivered
- **THEN** the label uses the fr-CA template and still reads "Danforth"

### Requirement: Labels do not change which alerts are delivered
Adding the label SHALL NOT change which alerts match a rider, how often they are sent, or how repeats are suppressed. An alert already delivered without a label SHALL NOT be sent again because its title gained one.

#### Scenario: Alert delivered before the change
- **GIVEN** an alert was delivered to a rider before labels shipped
- **WHEN** the labelling change is deployed and the alert is still active
- **THEN** the rider does not get it again
