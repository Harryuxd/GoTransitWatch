# Proposal

## Why

Four new Buses designs were tried on a phone beside the current one. Classic was chosen. Riders also need to narrow Buses to one bus number.

## What Changes

- Classic stays the Buses design. Stops, Map, Leave by, Headsign, the debug switcher and the nearby list (with its analytics event) are removed before release.
- An "All buses" menu filters by bus number, with GO-logo capsules like the Routes line menu. It is a popover so badges are full size and scrolling survives refreshes.

## Capabilities

### New Capabilities
- `bus-route-filter`: The bus number menu on Buses.

### Modified Capabilities

_None._

## Impact

- `ShellBusesView`, `BusRouteFilterMenu`, `Localizable.xcstrings`, `memory.md`; UI tests and a debug launch argument in `EntitlementManager`.
- Depends on `replace-up-tab-with-buses`.
