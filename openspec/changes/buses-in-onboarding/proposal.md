# Proposal

## Why

Onboarding asks riders to pick their stations and lines but never their buses, even though Buses is now a main tab and most of GO's alerts are bus delays (e.g. 2026-11-29: Routes 19, 25, 40 and 90–96). Bus riders finish onboarding with nothing followed for the way they actually travel, and get no alerts for their routes.

## What Changes

- New onboarding page **Your buses**, after **Select your stations and lines** and before notifications.
- Riders pick GO bus route numbers from a searchable list (badge + route name, e.g. "40 · Hamilton / Toronto Express"). Picks are the same starred bus numbers the Buses route menu already pins.
- The page is optional: Continue is always on and Skip for now moves to notifications without picking.
- Followed bus routes drive service-alert notifications, like followed lines and stations: the app sends them in its alert subscription and the server notifies the rider when GO posts an alert tagged with that route. The local fallback notifier matches them too.
- Loading, empty-search and offline states for the route list.
- Free for everyone, like line and station favourites.

Out of scope: picking bus stops or stop pairs in onboarding, suggesting routes near the rider's stations, and changing the Buses tab.

## Capabilities

### New Capabilities
- `onboarding-bus-routes`: the onboarding step where riders follow GO bus routes, its states, and where the picks are stored.
- `bus-route-alert-notifications`: service-alert notifications for followed GO bus routes (subscription field, server matching, local fallback).

### Modified Capabilities
<!-- None: favourite alert notifications for lines and stations have no archived spec yet (pending change station-label-in-alert-notifications). -->

## Impact

- App: `Views/Onboarding/OnboardingView.swift` (new step between favourites and notifications, analytics step name), new `OnboardingBusRoutesPage.swift`, `ShellRouteCatalog` bus entries (loaded at cold start), `AppSettings.favoriteBusNumbers` / `toggleFavoriteBusNumber`.
- App alerts: `FavouriteAlertPushManager` subscription gains `busRouteCodes`; `FavouriteAlertNotifier` matches `scopeRouteCodes`.
- Server: `lib/favourite-alerts.ts` (`validateSubscription` accepts `busRouteCodes`, `matchingNewAlerts` matches `routeCodes`), `tests/favourite-alerts.test.ts`. Deploy the server before shipping the app; older apps simply omit the field.
- Settings gets a Buses row next to Lines and stations that opens the same page in a sheet (as `LinesAndStationsSheet` reuses `OnboardingFavouritesPage`), so riders can change them later.
- New strings in `Localizable.xcstrings` (7 locales); route names untranslated.
- `memory.md` onboarding flow and change log.
