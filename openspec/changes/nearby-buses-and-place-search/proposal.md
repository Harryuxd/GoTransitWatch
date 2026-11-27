# Proposal

## Why

Buses opens on an empty board, bus trips can't be saved like train routes, and Search only knows GO stops and routes, not addresses.

## What Changes

- Buses shows the closest GO buses and fills From with the closest stop.
- Bus stop pairs can be favourited, like train routes.
- Search finds addresses and places with Apple Maps and plans from the best GO stop.
- A second Search design, switched in Developer settings. Release builds keep the current one.

## Capabilities

### New Capabilities
- `nearby-buses`: Closest buses, closest stop and favourites on Buses.
- `place-search`: Places in Search and the trial design.

### Modified Capabilities

_None._

## Impact

- Buses and Search views, `AppSettings`, analytics, privacy text, `Localizable.xcstrings`, `memory.md`.
