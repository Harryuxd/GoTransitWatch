# Design

## Context

Onboarding (`OnboardingView`) pages through `[.favourites, .notifications]` after the splash; `OnboardingFavouritesPage` writes `favoriteLineCodes` / `favoriteStationCodes`, and Settings reuses it in `LinesAndStationsSheet`. Starred bus numbers already exist as `AppSettings.favoriteBusNumbers` (`toggleFavoriteBusNumber`), pinned in `BusRouteFilterMenu`. Bus routes come from `ShellRouteCatalog.busRoutes` (GO `/Schedule/Line/All`, App Group cached 24 h, warmed in `LaunchColdStart`). Route entries have a number, name and direction headsigns but no stop list.

Favourite alert delivery: the app posts `{lineCodes, stationCodes, ...}` to `api/alert-subscriptions`; the minute cron's `matchingNewAlerts` matches `alert.lineCodes` / `stationCodes`. `parseFavouriteAlerts` already extracts `routeCodes` (numeric GO `Lines` tags) for the scope label.

## Goals / Non-Goals

**Goals:**
- One picker view used by onboarding and Settings.
- Bus route alerts reuse the existing once-per-alert delivery and dedup; no new server function (Hobby allows 12, 11 used).

**Non-Goals:**
- Route suggestions from the rider's stations (the catalogue has no stops per route).
- Bus stop favourites in onboarding.

## Decisions

1. **New step enum case `.buses` between `.favourites` and `.notifications`.** `steps` becomes `[.favourites, .buses, .notifications]`. Skip for now on favourites keeps today's behaviour (`skipFavourites()`). Analytics logs `onboardingStepViewed(step: "buses")`. Alternative: put buses inside the stations page as a third section. Rejected: that page is already long on iPhone and its header copy is about trains.
2. **`OnboardingBusRoutesPage` reads `ShellRouteCatalog.shared.busRoutes`** and calls `refreshIfNeeded()` on appear; it observes `didUpdateNotification`. States: placeholders while empty and refreshing, can't-load with Try again when refresh fails with no cache, no-match for search. Rows reuse `GOBusRouteBadge` / chip styling from `OnboardingFavouriteChip`.
3. **Store picks in `favoriteBusNumbers`** (no new key), so onboarding and the Buses menu stay in sync for free. Normalize numbers by stripping leading zeros and uppercasing letter suffixes before storing.
4. **Subscription field `busRouteCodes: [String]`** (≤100, ≤16 chars each). `enabled` becomes true when lines, stations *or* bus routes are non-empty. Server: `validateSubscription` reads it as optional, defaulting to `[]`; `matchingNewAlerts` adds `a.routeCodes.some(c => routes.has(c))` after the same normalization. The Redis index condition in `saveAlertSubscription` counts bus routes too. Alternative: send bus routes inside `lineCodes`. Rejected: route "41" and future numeric line codes would collide, and older servers would silently ignore unknown line codes anyway.
5. **Local fallback** (`FavouriteAlertNotifier`) matches `alert.scopeRouteCodes` against `favoriteBusNumbers` with the same normalization.
6. **Settings › Buses** row opens a `BusRoutesSheet` hosting the same page, mirroring `LinesAndStationsSheet`.

## Risks / Trade-offs

- [Bus delays are frequent] → riders following busy routes may get several notifications a day; they chose those routes, and the existing Line & station service alerts toggle turns them off.
- [GO posts some bus alerts without route tags] → those won't match; the scope-label work found GO tags current bus delays with route codes.
- [Older servers] → deploy the server first; an app sending `busRouteCodes` to an old server is still accepted (unknown fields are ignored) but buses-only riders would read as disabled there, so server-first ordering matters.

## Migration Plan

1. Deploy the server change (accepts and matches `busRouteCodes`).
2. Ship the app. Existing riders' starred bus numbers start receiving alerts on the next subscription sync. Call this out in release notes.
