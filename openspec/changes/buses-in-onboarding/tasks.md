# Tasks

## 1. Server: bus route alerts

- [x] 1.1 `validateSubscription` accepts optional `busRouteCodes` (≤100 entries, ≤16 chars, numbers normalized: no leading zeros, uppercase suffix), defaulting to `[]`
- [x] 1.2 `matchingNewAlerts` matches `alert.routeCodes` against followed routes with the same normalization; the Redis index counts bus routes as an active subscription
- [x] 1.3 Tests: Route 19 delay reaches a route-19 follower once, Route 40 doesn't, "019" matches "19", buses-only subscription is active, a subscription without the field still works
- [x] 1.4 Typecheck, run `test:notifications`, deploy to production and confirm the minute poll runs cleanly

## 2. App: subscription and local fallback

- [x] 2.1 `FavouriteAlertPushManager` sends `busRouteCodes` from `favoriteBusNumbers`; `enabled` counts bus routes; resync when `favoriteBusNumbers` changes
- [x] 2.2 `FavouriteAlertNotifier` matches `scopeRouteCodes` against followed bus numbers
- [x] 2.3 Normalize stored bus numbers in `toggleFavoriteBusNumber`, with a one-time migration of existing values
- [x] 2.4 Unit tests for subscription body, enabled rule and local matching

## 3. App: onboarding step and Settings

- [x] 3.1 `OnboardingBusRoutesPage`: searchable route list (badge + name, sorted by number), toggles `favoriteBusNumbers`
- [x] 3.2 States: placeholder rows while loading, can't-load with Try again (Continue and Skip still on), no-match search
- [x] 3.3 Add `.buses` step between favourites and notifications, footer Continue / Skip for now, analytics step name `buses`
- [x] 3.4 Settings › Buses row opening `BusRoutesSheet` with the same page
- [ ] 3.5 Check on iPhone, iPad and iPhone Duo layouts, Dynamic Type and VoiceOver selected state
- [ ] 3.6 UI test: onboarding shows stations → buses → notifications, and a followed route appears pinned in the Buses menu

## 4. Localization and docs

- [x] 4.1 New strings (Your buses title/subtitle, Find a bus route, can't-load, no-match, Settings › Buses) in all 7 locales with translator comments, `needs_review`, route numbers and names untranslated; validate with `xcstringstool`
- [x] 4.2 Update `memory.md` onboarding flow, Buses favourites and change log; note server-first deploy in release notes
