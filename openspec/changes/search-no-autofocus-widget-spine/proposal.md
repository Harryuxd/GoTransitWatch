# Proposal

## Why

Three small rough edges riders hit often:

- The Search tab raises the keyboard on its own when it opens and again at every step (line number, From, To). That covers the results and the board before the rider has decided to type.
- When a route name is too long for one line, the small Home Screen widget stacks the stops behind a plain `arrow.down`. It doesn't match the stop spine used everywhere in the app.
- The Settings sheet still feels slow to open, even on the second or third reopen.

## What Changes

- Search tab (`ShellAddRouteFlow`) no longer focuses its text field automatically when the tab opens or the flow moves to a new step. The keyboard appears only when the rider taps the field.
- The Routes stop picker sheet (`ShellStopSearchSheet`) keeps its autofocus. Riders open that sheet specifically to type a stop, so it is out of scope.
- The stacked "From / To" widget header (`WidgetSimpleCorridorHeader`) replaces the `arrow.down` glyph with a two-stop mini spine: a line-coloured rail with a white dot beside each stop name, modelled on `ShellStopSpine`. The single-line header is unchanged.
- Settings does less work on each open:
  - Row destinations are built only when tapped.
  - Objects used only by the debug-only Developer section no longer redraw the whole sheet.
  - Rows below the fold are built lazily.
- An open timing signpost (`open.settings`) is added to measure the result.

## Capabilities

### New Capabilities
- `route-search-flow`: How the Search tab's Add Route flow accepts input (focus and keyboard behaviour across its steps).
- `widget-route-header`: How Home Screen widgets label the route they show (single-line title vs. stacked From / To with a spine).
- `settings-sheet`: How quickly and smoothly the Settings sheet opens and reopens.

### Modified Capabilities
_None. No specs exist yet in `openspec/specs/`._

## Impact

- `Go Transit-Tracker/Views/Shell/ShellAddRouteFlow.swift`: remove the `.onAppear` autofocus on the search field. The `.onChange(of: searchFocused)` paywall gate stays.
- `GoTransitTrackerWidgets/ShellWidgetUI.swift`: `WidgetSimpleCorridorHeader` gains an optional line colour and draws the mini spine. Its callers, `WidgetRouteBoard` (Routes widget, ~line 553) and `WidgetMyTrainsBoard` (~line 671), pass the trip's line colour.
- `Go Transit-Tracker/Views/Settings/SettingsView.swift`:
  - Value-based navigation instead of eager `NavigationLink { destination }`.
  - The Developer section moves into its own view that owns the `AdsManager` / `NetworkMonitor` observation.
  - `LazyVStack` for the section list.
  - Signpost on open.
- Free vs Pro: unchanged. Widgets stay Pro. Search stays gated by `tripPlanner`; free riders already skipped autofocus. Settings is available to everyone.
- No new user-facing strings, no API or data changes.
- `memory.md` change log.
