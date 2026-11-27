# Design

## Context

- Search autofocus lives in the search field's `.onAppear` in `ShellAddRouteFlow.swift` (~line 1798): a 200 ms sleep, then `searchFocused = true`. The field carries `.id(placeholder)`, so it is rebuilt and the `.onAppear` re-fires on every step. The free-rider paywall gate is a separate `.onChange(of: searchFocused)` (~line 1258) and does not depend on autofocus.
- The widget header is `WidgetSimpleCorridorHeader` in `GoTransitTrackerWidgets/ShellWidgetUI.swift`. A `ViewThatFits` picks the one-line title, or falls back to `arrow.down` plus a two-line From / To stack. It has two callers: `WidgetRouteBoard` and `WidgetMyTrainsBoard`.
- `ShellStopSpine` (app target) draws a 14 pt line-coloured capsule rail with 10 pt white dots on 30 pt rows, and depends on app-only `ShellTheme`. The widget target already uses `GOLine.find(code:)` and `Color(hex:)` (see `TripReminderLiveActivity.swift`), with `#00853F` as the GO green fallback.
- Settings is presented by `ShellMainTabChrome` (~line 63) as a plain `.shellSheet` (a thin wrapper over `.sheet`), with no `ShellPresentedContent` skeleton. SwiftUI destroys the content on dismiss, so every open rebuilds `SettingsView` from scratch. On each build:
  - `navRow` uses `NavigationLink { destination }`, which constructs every destination view up front: `AppIconSelectionView`, `NotificationPreferencesView`, `TransitMapsListView`, `FeatureRequestsView`, plus `DiagnosticsView` and the Live Activity debug views in Debug builds.
  - `SettingsView` observes `AdsManager.shared` and `NetworkMonitor.shared`, which only the `#if DEBUG` `developerSection` reads. Any `@Published` change on either object redraws the whole sheet.
  - All sections sit in a plain `VStack` inside the `ScrollView`, so off-screen rows (support, subscriptions `TimelineView`, Metrolinx footer, analytics, developer) are built on open.
  - After open, `.task` waits 500 ms and then calls `AlertsFeed.ensureLoaded()`, which returns immediately once alerts are warm, and `refreshPushNotificationAuthorization()` runs.
- `ShellOpenSignpost` (Points of Interest, `ca.gotransitwatch.perf`) already exists for "tap → content mounted" timing.

## Goals / Non-Goals

**Goals:**
- Remove autofocus with the smallest possible edit.
- A widget spine that reads as the same visual family as `ShellStopSpine`, sized for two lines of 15 pt text.
- Settings opens with content in the first frame, the same on every reopen, verified with a signpost and Instruments rather than by feel.

**Non-Goals:**
- Stop picker sheet autofocus (kept, see spec).
- The Lock Screen widget's `FROM → TO` arrow in `NextDeparturesLockScreenView`. It is a tinted accessory family where a coloured rail would render monochrome.
- Intermediate stops, times or progress on the widget spine.
- Changing the sheet's own presentation animation or detents. The UIKit slide-up duration is fixed.
- Redesigning Settings or reordering its rows.

## Decisions

- **Delete the `.onAppear` block rather than guard it.** Nothing else depends on it, and a flag would just add state. Alternative: autofocus only on the first step. Rejected because the rider asked for no automatic keyboard on navigation.
- **New widget-local view (`WidgetRouteSpine`) instead of sharing `ShellStopSpine`.** Sharing would mean adding the app view to the widget target and pulling in `ShellTheme` and the tap, platform and progress logic. A widget-local view of about 20 lines keeps the extension lean. Alternative: move `ShellStopSpine` into `Shared/`. Rejected as too much churn for a two-dot decoration.
- **Spine proportions:** rail is a capsule about 6 pt wide, with white dots about 5 pt across, centred on each name's line and stretching the height of the two-line stack. That is roughly the app's rail-to-dot ratio, scaled for 15 pt text. Final values get tuned against a device screenshot.
- **Spine line colour:** add `lineColor: Color?` to `WidgetSimpleCorridorHeader`, defaulting to nil so existing callers keep compiling. `WidgetRouteBoard` passes the first row's `lineCode`; `WidgetMyTrainsBoard` passes `trains.first?.lineCode`. Both resolve through `GOLine.find(code:)?.color` and fall back to `#00853F`.
- **Spine accessibility:** apply `.accessibilityHidden(true)` to the spine. The two `Text`s keep their order.
- **Measure Settings before and after.** Add an `open.settings` interval with `ShellOpenSignpost`. It begins at the gear tap (`navigation.isPresentingSettings = true` in `ShellAddRouteFlow` and the other gear sites) and ends in the Settings root's first `onAppear`. Record a baseline Instruments trace (Points of Interest + Hangs + SwiftUI) on device in Release before changing code. Debug builds are unoptimised and include the Developer section, so they overstate the cost and aren't the acceptance target.
- **Lazy row destinations.** Replace `NavigationLink { destination }` in `navRow` with `NavigationLink(value:)` plus one `.navigationDestination(for: SettingsDestination.self)` on the Settings root. `SettingsDestination` is an enum with a case per page. Destinations are then built only when pushed. Alternative: wrap each destination in a lazy view. Rejected because value-based navigation is the native pattern and keeps one routing switch.
- **Narrow observation.** Drop the `AdsManager`, `NetworkMonitor` and `AppIconManager` `@ObservedObject`s from `SettingsView`. Wrap only the rows that read them (ad placement toggles, Simulate offline, App icon) in a small generic `SettingsObserving` view that owns the observation. This is the same idea as `SettingsUnreadAlertsBadge`. It's preferred over extracting a whole `SettingsDeveloperSection`, which would have meant making every private row helper shareable.
- **Seed push-notification status.** `pushNotificationAuthorization` started as `.notDetermined` on every open, so the row drew as the "Off" menu and then flipped to the preferences link mid slide-up. It now starts from the last status read, in a static, and only writes state when the status actually changed.
- **Lazy list.** Change the section container to `LazyVStack(spacing: 0)`. Sections are self-contained cards with no cross-section layout, so lazy building is safe.
- **No skeleton or deliberate delay.** Settings is a static form. The goal is real content in the first frame, so it keeps opening without `ShellPresentedContent`.
- **Keep the 500 ms alerts `.task`.** It already returns immediately when warm, and on a cold first open it keeps the disk read off the slide-up.

## Risks / Trade-offs

- [Riders who relied on the instant keyboard now need one extra tap] → This is the intended behaviour; Search remains one tap from typing.
- [Dark line colours (Barrie navy `#003768`) on the dark widget background may be hard to see] → Check in the screenshot pass. If needed, add a thin white outline to the rail; the white dots already stand out.
- [Line colour changes with the next departure, so a mixed-line corridor could change rail colour between timeline entries] → Acceptable: it matches the departure shown under the header.
- [The baseline trace may show the cost is elsewhere, for example in the nested sheet presentation or `ShellSheetPlacement`] → The signpost and trace come first, so the fixes can be re-aimed before code changes. If the cost is the presentation itself, record it and stop rather than restructuring the sheet stack in this change.
- [`LazyVStack` can shift scroll position when rows above change height] → Settings rows are fixed-height cards. Verify scrolling to the bottom and back once.
- [Value-based navigation in the iPad floating pane (`usesFloatingPhonePane`)] → Keep the `.ignoresSafeArea` modifier inside the destination switch and check both iPhone and iPad layouts.
