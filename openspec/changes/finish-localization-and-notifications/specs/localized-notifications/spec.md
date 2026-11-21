# Spec Delta

## Purpose

Ensures every notification a rider receives, whether scheduled on the device or pushed by the server, is written in the rider's language with the same protected-term rules as the app.

## ADDED Requirements

### Requirement: Rider locale is known to the server
The app SHALL send the rider's preferred supported locale when registering a Live Activity session, a scheduled start or an alert subscription, and SHALL update it when the language changes.

#### Scenario: Registration includes locale
- **WHEN** the app registers a tracked trip while the device language is Punjabi
- **THEN** the server stores locale `pa` for that session

#### Scenario: Older app build
- **WHEN** a registration arrives without a locale
- **THEN** the server uses `en`

#### Scenario: Unsupported language
- **WHEN** the device language is not one of the seven supported locales
- **THEN** the app sends `en`

### Requirement: Server push text is localized
Server-composed notifications SHALL render title and body in the stored locale for: can't confirm, trip cancelled, platform or gate changed, delayed, boarding or arrived at origin, approaching destination, welcome to destination, approaching stop, trip coming up, and batched service alerts.

#### Scenario: Delay push in French
- **WHEN** a trip with locale `fr-CA` becomes 8 minutes late
- **THEN** the push title and body are French with the line, station names and number preserved

#### Scenario: Missing translation
- **WHEN** a message key has no entry for the locale
- **THEN** the server sends the English text and logs the missing key

### Requirement: Protected terms in push text
Station names, line names and codes, platform labels from GO, `PRESTO` and `GO Transit` MUST appear verbatim in localized push text.

#### Scenario: Arrival reminder
- **WHEN** a Spanish arrival push mentions PRESTO
- **THEN** "PRESTO" is unchanged

### Requirement: Third-party alert text is not machine-translated
Alert text authored by Metrolinx SHALL be delivered as published; only the app's own title, batching text and fallback wording MUST be localized.

#### Scenario: Favourite line alert
- **WHEN** a GO alert is pushed to a Hindi user
- **THEN** the body is GO's published text and the surrounding title and "N service alerts" wrapper are Hindi

### Requirement: Device notifications use localized strings
Notifications composed on the device (tracked-trip, reminders, favourite-alert batches) SHALL use the string catalog and the device language, with pluralization where counts appear.

#### Scenario: Batched alerts
- **WHEN** three favourite alerts arrive together on a zh-Hans device
- **THEN** the title and body are Simplified Chinese with the count of 3

### Requirement: Free and Pro behavior unchanged
Localization MUST NOT change which notifications are sent or which require Pro.

#### Scenario: Free user
- **WHEN** a Free user in any locale does not have trip tracking
- **THEN** they receive the same notification set as an English user

### Requirement: Push length limits
Localized Live Activity alerts MUST fit APNs payload limits and remain readable on the Lock Screen.

#### Scenario: Longest locale
- **WHEN** the longest-rendered locale for any message is generated
- **THEN** the payload stays under 4 KB and the title is at most 60 characters
