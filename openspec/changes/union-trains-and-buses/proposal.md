# Proposal

## Why

Riders at Union Station Bus Terminal see a zone, then a gate, when a bus is ready to board. The Union tab only offers train Departures and Arrivals, and the Open Data feed leaves those boarding spots blank. GO’s own departure board already publishes the zone and gate.

## What Changes

- **BREAKING**: The Union tab drops the Departures / Arrivals dropdown. The control under the Union title becomes a Trains / Buses switch. Arrivals are not shown on this tab.
- Trains keeps today’s Union train departure board, the GO line menu (“All lines”), and the service-date calendar.
- Buses shows upcoming departures from Union Station Bus Terminal. The line menu switches to the bus equivalent: bus routes on that board, with an all-routes choice, using the same route-number matching as the Buses tab.
- Each bus row shows the zone when GO has posted one, and the gate when GO has posted one. A missing gate stays blank rather than showing a placeholder.
- The Union tab stays behind the existing Pro gate for Union departures. Zone and gate are part of that board, not a new purchase.
- Buses on this tab are the live upcoming board only. The calendar stays on Trains and is hidden on Buses, because this departure feed has no service date.
- Other stations are out of scope. The same departures service returns `zone` and `gate` fields for other stops, but a morning check on 1 December 2026 filled them only at Union bus terminal (`02300`). Oakville, Square One, and Bramalea buses came back with an empty zone and, where GO has a fixed bay, a platform number instead.

## Capabilities

### New Capabilities

- `union-board`: The Union tab’s Trains and Buses boards, including the bus route filter and live zone and gate.

### Modified Capabilities

- None. `openspec/specs/` has no existing capabilities.

## Impact

- Union tab UI in `UnionV2View` and `UnionViewModel` (direction, line filter, date picker, board rows).
- A new client for GO’s website departures service (`/stops/02300/departures`), separate from Metrolinx Open Data.
- Existing platform-chip wording already understands “Zone” and “Gate”.
- New user-facing strings for the switch and the bus “all routes” label, in the supported Ontario languages.
- `memory.md` needs a change-log update when this ships.
