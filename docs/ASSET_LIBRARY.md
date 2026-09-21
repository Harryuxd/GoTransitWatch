# Asset library

Browse `Go Transit-Tracker/Assets.xcassets` for app images and `GoTransitTrackerWidgets/Media.xcassets/Colors` for the shared color library in Xcode. Folders are organizational groups without namespaces, so all existing image and color lookups retain their names. AppIcon remains at the catalog root for Xcode’s app-icon setting.

## Folders

- **Colors / Theme** — existing light/dark surfaces, text and accent pairs from ShellTheme and FlightyTheme.
- **Colors / Brand** — existing AccentColor and GOGreen, transit green and UP Express blue.
- **Colors / Transit Lines** — GO line colors; existing BarrieLine retains its dark appearance.
- **Colors / Status** — service statuses and alert colors.
- **Colors / Departure Board** — Solari surfaces and LED colors.
- **Colors / Subscriptions** — lifetime subscription gold and brown palette.
- **Colors / Specialty** — passport, wrapped, badge and Pro colors.
- **Logos / App, Transit Operators** — app identity and operator logos, including existing white/black variants.
- **Illustrations / Trains, Train Formations, Tracks, Landmarks, Onboarding** — grouped by subject and use.
- **Artwork / Subscriptions, Passport** — feature artwork.

Widget media uses matching Logos and Illustrations folders in `GoTransitTrackerWidgets/Media.xcassets`. The color library lives in Media.xcassets because that catalog is included in both the app and widget targets, including AccentColor.

## Color reference

The code now loads these named colors directly. ShellTheme and the Color theme aliases use the adaptive Theme swatches; status, board, subscription, brand and known GO line display colors use their corresponding assets. Edit a color set to update its connected UI. System semantic colors, runtime route hex values and per-view opacity modifiers remain in code. WidgetInk and WidgetLime intentionally remain fixed colors, preserving the widgets’ existing appearance instead of adopting the app’s adaptive palette. GO line raw hex strings remain available as transport/model metadata.

Hex values below use sRGB; tuples include alpha. ThemePaper and ThemePrimaryText intentionally retain their different existing light values. GOGreen retains its original decimal components and is not silently normalized to a similar green.

| Asset name | Folder | Light / Any | Dark |
| --- | --- | --- | --- |
| ThemeCanvas | Theme | F2F4F7 | 231F20 |
| ThemeElevated | Theme | FFFFFF | 2C2829 |
| ThemePaper | Theme | 18181B | FFFFFF |
| ThemeAccent | Theme | 3E8314 | B6DC79 |
| ThemeOnAccent | Theme | FFFFFF | 231F20 |
| ThemeSheet | Theme | FFFFFF | 231F20 |
| ThemeCard | Theme | FFFFFF | 2C2829 |
| ThemeCardBorder | Theme | E9E9EE | ('FFFFFF', 0.1) |
| ThemeGrabber | Theme | C7C7CC | ('FFFFFF', 0.3) |
| ThemeField | Theme | F1F1F4 | ('FFFFFF', 0.1) |
| ThemePrimaryText | Theme | 111114 | FFFFFF |
| ThemeSecondaryText | Theme | 6C6C70 | ('FFFFFF', 0.6) |
| ThemeTertiaryText | Theme | 8E8E93 | ('FFFFFF', 0.42) |
| ThemeAccentSoft | Theme | ('3E8314', 0.12) | ('B6DC79', 0.2) |
| StatusOnTime | Status | 1E9E4A | 1E9E4A |
| StatusLate | Status | D2453A | D2453A |
| ServiceExpress | Status | C9A227 | C9A227 |
| StatusWarning | Status | FFB020 | FFB020 |
| StatusCancelled | Status | FF6B4A | FF6B4A |
| StatusCancelledSoft | Status | FFD6D6 | FFD6D6 |
| AlertAmber | Status | E6960A | E6960A |
| AlertTextLight | Status | FFE8A8 | FFE8A8 |
| AlertTextDark | Status | 8A5C12 | 8A5C12 |
| TransitGreen | Brand | 00853F | 00853F |
| UPExpressBlue | Brand | 0075D2 | 0075D2 |
| MapLocationGreen | Brand | 006847 | 006847 |
| WrappedDeepGreen | Specialty | 00251A | 00251A |
| BrandGreen | Brand | 3E8314 | 3E8314 |
| PassportGreen | Specialty | 0C7A3C | 0C7A3C |
| PassportDeepGreen | Specialty | 0A5A2C | 0A5A2C |
| ProGreen | Specialty | 2A9C64 | 2A9C64 |
| BadgeYellow | Specialty | F5C518 | F5C518 |
| BoardAmberLED | Departure Board | FFAE19 | FFAE19 |
| BoardGreenLED | Departure Board | 00E676 | 00E676 |
| BoardCanvas | Departure Board | 0E1117 | 0E1117 |
| BoardChip | Departure Board | 1F2430 | 1F2430 |
| BoardPanel | Departure Board | 171B24 | 171B24 |
| BoardRow | Departure Board | 11141B | 11141B |
| LakeshoreWestLine | Transit Lines | 98002E | 98002E |
| LakeshoreEastLine | Transit Lines | EE3124 | EE3124 |
| KitchenerLine | Transit Lines | 008652 | 008652 |
| RichmondHillLine | Transit Lines | 0097A9 | 0097A9 |
| StouffvilleLine | Transit Lines | 7C4D25 | 7C4D25 |
| MiltonLine | Transit Lines | F58220 | F58220 |
| LifetimeTitle | Subscriptions | RGB 1.0, 0.97, 0.88 | Same |
| LifetimeSubtitle | Subscriptions | RGB 0.98, 0.9, 0.72 | Same |
| LifetimePrice | Subscriptions | RGB 1.0, 0.96, 0.87 | Same |
| LifetimeDetail | Subscriptions | RGB 0.96, 0.88, 0.68 | Same |
| LifetimeButtonText | Subscriptions | RGB 1.0, 0.95, 0.84 | Same |
| LifetimeGradientLight | Subscriptions | RGB 0.99, 0.88, 0.54 | Same |
| LifetimeGradientDark | Subscriptions | RGB 0.94, 0.74, 0.3 | Same |
| LifetimeInk | Subscriptions | RGB 0.16, 0.09, 0.03 | Same |
| LifetimeDeepBrown | Subscriptions | RGB 0.37, 0.2, 0.06 | Same |
| LifetimeBronze | Subscriptions | RGB 0.63, 0.39, 0.12 | Same |
| LifetimeGold | Subscriptions | RGB 0.84, 0.58, 0.18 | Same |
| LifetimeHighlight | Subscriptions | RGB 0.98, 0.84, 0.49 | Same |
| LifetimeShadow | Subscriptions | RGB 0.23, 0.12, 0.02 | Same |
