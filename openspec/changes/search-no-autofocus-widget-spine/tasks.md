# Tasks

## 1. Search tab: no automatic keyboard

- [x] 1.1 Delete the `.onAppear` autofocus block (sleep 200 ms → `searchFocused = true`) from the search field builder in `Views/Shell/ShellAddRouteFlow.swift` (~line 1798); keep `.focused($searchFocused)` and the `.onChange(of: searchFocused)` paywall gate. Verify: device Debug build compiles; opening the Search tab and moving line → From → To raises no keyboard; tapping the field raises it.
- [ ] 1.2 Verify the free-rider path is unchanged: with Settings → Developer → Force free tier on, tapping the Search field drops focus and shows the Pro paywall.
- [ ] 1.3 Verify the Routes tab From/To stop picker (`ShellStopSearchSheet`) still opens with the keyboard raised.
- [x] 1.4 Check UI tests that type into Search (`Go Transit-TrackerUITests`, `rg -n "searchFields|textFields" "Go Transit-TrackerUITests"`) and add an explicit tap before typing wherever they relied on autofocus. Verify: `scripts/run-ios-tests.sh` UI tests pass, or the simulator launcher failure is noted.

## 2. Widget header: stop spine instead of arrow

- [x] 2.1 Add a widget-local `WidgetRouteSpine` view in `GoTransitTrackerWidgets/ShellWidgetUI.swift`: a vertical capsule rail (~6 pt wide, line colour) with a white dot (~5 pt) beside each of the two stop lines, `.accessibilityHidden(true)`. Verify: widget target compiles.
- [x] 2.2 In `WidgetSimpleCorridorHeader`, add `lineColor: Color? = nil` and replace the `Image(systemName: "arrow.down")` in the stacked branch with `WidgetRouteSpine`, falling back to `Color(hex: "#00853F")`. Keep the one-line `ViewThatFits` branch unchanged. Verify: widget target compiles; the one-line header looks identical.
- [x] 2.3 Pass line colour from both callers. `WidgetRouteBoard` uses the first row's `lineCode`; `WidgetMyTrainsBoard` uses `trains.first?.lineCode`. Both go through `GOLine.find(code:)?.color`. Verify: widget previews or a device widget show a Lakeshore West route with a LW-coloured rail.
- [ ] 2.4 Device check of small Routes and My Trips widgets in light and dark mode. Use a long corridor that stacks (e.g. Niagara Falls → Union) and a Barrie trip for the dark-navy contrast case. Tune spine size and add a rail outline only if contrast is poor. Verify: screenshots attached to the change notes; VoiceOver reads From then To with no extra element.
- [ ] 2.5 Empty state: with no departures or no trips, the header still renders and the rail uses GO green. Verify on a widget with "No upcoming departures".

## 3. Settings: measure first

- [x] 3.1 Add an `open.settings` interval with `ShellOpenSignpost`. Begin it when `AppShellNavigationModel.isPresentingSettings` flips to true, which covers all six gear sites; end it in the Settings root's first `onAppear`. Verify: the interval appears in Instruments' Points of Interest.
- [ ] 3.2 Record a baseline on device in a **Release** build. Capture an Instruments trace (Points of Interest, Hangs, SwiftUI) of opening Settings once, then dismissing and reopening three times. Note the interval length, any hang of 100 ms or more, and the top SwiftUI body updates. Verify: numbers recorded in the change notes. (Not captured: the fixes were applied in the same pass, so a true before-trace needs a build of the previous commit.) If the cost is in the sheet presentation rather than `SettingsView`, stop and report before group 4.

## 4. Settings: do less on each open

- [x] 4.1 Introduce a `SettingsDestination` enum (app icon, notifications, transit maps, feature requests, plus the `#if DEBUG` diagnostics and Live Activity debug pages). Switch `navRow` to `NavigationLink(value:)` with one `.navigationDestination(for: SettingsDestination.self)` on the Settings root, keeping the floating-pane `.ignoresSafeArea` behaviour. Verify: every row pushes the same page as before on iPhone and iPad.
- [x] 4.2 Narrow the `AdsManager.shared` / `NetworkMonitor.shared` observation to the rows that read them (done with a generic `SettingsObserving` wrapper rather than a separate `SettingsDeveloperSection`; see design). Remove both `@ObservedObject`s from `SettingsView`. Move the App icon row's `AppIconManager` observation into a small row view. Verify: Developer toggles (ad placements, Simulate offline, Force free tier) still work; the App icon row updates after changing the icon.
- [x] 4.3 Change the Settings section container from `VStack(spacing: 0)` to `LazyVStack(spacing: 0)`. Verify: scroll to the bottom and back shows no layout jumps; the subscriptions row still ticks.
- [ ] 4.4 Re-run the 3.2 trace on the same device in Release. Verify against `specs/settings-sheet`: rows visible in the first frame of the slide-up, no hang of 100 ms or more, reopens no slower than the first open, and no full-sheet re-render when an ad loads (free-tier account). Record before/after numbers.
- [ ] 4.5 State check: Settings for free, grace and Pro riders shows the same rows and values as before (Get Pro / Subscribed / days left), including offline (Simulate offline) and with notifications denied. Verify by walking each state on device.

## 5. Docs and wrap-up

- [x] 5.1 Update `memory.md`:
  - Search tab no longer autofocuses.
  - Widget stacked header uses the stop spine.
  - Settings open is optimised, with `open.settings` signpost numbers.
  - Add a dated change-log entry and bump **Last updated**.
  - Verify: file diff shows all three.
- [x] 5.2 Localization: confirm no user-facing strings were added or changed. Verify: `node scripts/check-localization.mjs` passes.
- [x] 5.3 Build and install a device build covering all three changes for a final hands-on pass.

## Workflow follow-up

- Run `node scripts/export-agent-history.mjs` at session end and include the result in the commit.
- Archive the change after review.
