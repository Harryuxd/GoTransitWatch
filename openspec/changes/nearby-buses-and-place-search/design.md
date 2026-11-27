# Design

## Context

GO bus stops, coordinates, timetable and live times are already in the app. Apple Maps provides place search without a key.

## Decisions

- **Distances on the device.** Only stop codes and typed text leave the phone; place search uses a fixed GO area, not the rider's position.
- **A place maps to one GO stop.** Closest, unless a hub is within 400 m more. The rider sees where to get on and off and can change either end.
- **Trial design shares the model.** Only the header and lists differ, so results and route flows are one implementation.

## Risks / Trade-offs

- [Straight-line walking time] → shown as "about", distance only past 2 km.
- [Closest stop may have few trips] → planner allows transfers; From and To stay editable.
