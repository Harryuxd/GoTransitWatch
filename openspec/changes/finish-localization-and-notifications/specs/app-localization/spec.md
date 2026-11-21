# Spec Delta

## Purpose

Defines completeness, quality gates and formatting rules for in-app text across English, fr-CA, zh-Hans, zh-Hant, pa, es-MX and hi, covering the app, widgets, InfoPlist and Live Activity labels.

## ADDED Requirements

### Requirement: Catalog completeness
Every translatable key in `Localizable.xcstrings`, the widget catalog and `InfoPlist.xcstrings` SHALL have a value for each supported locale. Keys that must stay English MUST be marked `shouldTranslate: false`.

#### Scenario: Coverage check passes
- **WHEN** the coverage check runs on all catalogs
- **THEN** it reports zero missing locale cells for translatable keys

#### Scenario: New key added
- **WHEN** a developer adds a user-facing string without translations
- **THEN** the coverage check fails and names the key and locales

### Requirement: Format integrity
Translations MUST preserve every format specifier and plural variant of the source string.

#### Scenario: Specifier mismatch
- **WHEN** a translation drops or changes a `%@`, `%lld` or positional specifier
- **THEN** the coverage check fails for that key and locale

### Requirement: Protected terms stay verbatim
Station names, GO line names and codes, `GO Transit`, `Metrolinx`, `PRESTO`, `UP Express`, connecting carriers and URLs MUST NOT be translated, per `TRANSLATION.md`.

#### Scenario: Composite string
- **WHEN** a French user views "Transfer at Union Station"
- **THEN** the template words are French and "Union Station" is unchanged

### Requirement: Status labels are localizable
Live Activity and trip status labels SHALL be derived from status keys, not from matching English text, and MUST render in the device language.

#### Scenario: Delayed trip in French
- **WHEN** a delayed trip is shown on the Lock Screen with the device in fr-CA
- **THEN** the status and delay detail appear in French

### Requirement: Review state tracking
Machine-drafted strings SHALL remain `needs_review` until a reviewer approves them, and a review sheet per language MUST be exportable.

#### Scenario: Reviewer approves
- **WHEN** a language's review sheet is imported with approvals
- **THEN** approved strings move to `translated` and the rest stay `needs_review`

### Requirement: Compact UI fit
Translated text in the Dynamic Island, tab bar, platform capsules and Live Activity MUST NOT clip or overlap in any supported locale at default and large Dynamic Type sizes.

#### Scenario: Locale launch check
- **WHEN** the app is launched in each supported locale
- **THEN** the tab bar, Routes board and platform chips show no truncated primary labels
