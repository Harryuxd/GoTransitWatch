# Design

## Context

See proposal.md for why. The Union tab (`UnionV2View`) puts a Departures / Arrivals menu under the title and a GO line menu (`ShellHomeLineFilterMenu`, default “All lines”) beside the service-date calendar. Train rows come from Open Data. That feed’s platform fields are empty for Union buses.

GO’s website loads a different service for Union bus terminal `02300`:

`GET https://api.metrolinx.com/external/go/departures/stops/02300/departures?page=1&transitTypeName=B&pageLimit=20`

`busDepartures.items` includes `lineCode`, `service`, `tripNumber`, `scheduledTime`, `zone`, `gate`, and `info`. On 1 December 2026 every upcoming bus had a zone (A, B, or D). Only the bus about to leave also had a gate (`D` / `13`). `platform` and `scheduledPlatform` were null.

The same path for other stops returns the `zone` and `gate` keys, but they were null. Oakville and Bramalea put a bay in `scheduledPlatform` instead. `/stops/{code}/status/departures` does not include `zone` or `gate` at all. Union trains on `/stops/UN/departures` use `platform`, not a zone.

The website is written to send `Subscription-Key` from a public env var that falls back to empty. A browser-like request succeeded with no key. Python’s default client received HTTP 403.

## Goals / Non-Goals

**Goals:**

- Swap the Union direction menu for a Trains / Buses switch and load the bus board, zone, and gate from the departures service above.
- Keep the train board on its current Open Data path.
- Replace “All lines” with a bus-route filter only while Buses is selected.

**Non-Goals:**

- Arrivals, other stations, trip detail, Live Activities, and the Buses tab.
- Showing the bilingual `info` string (`Wait / Attendez - Bus`).
- A service-date bus board, or proxying this feed through the live-activity server.

## Decisions

### Trains / Buses is a switch, not another menu

The control under the title becomes a two-option switch, the same kind of choice as the Routes Trains / Buses control, not a chevron menu. Opening the tab selects Trains. `UnionViewModel.boardDirection` stops driving the UI. Arrivals loading is not started from this tab.

Alternative: keep a dropdown labeled Trains and Buses. Rejected because the rider asked to replace the dropdown with a switch.

### Buses call the website departures service directly

Add a small client that requests `/stops/02300/departures` with `transitTypeName=B` and a `pageLimit` large enough for the whole upcoming list (one call; the morning board had 20 rows). Decode `busDepartures.items`. Refresh on the same cadence as the live train board while Buses is visible. A failed refresh keeps the last rows. The first failure with no rows shows the existing Union error state and Try again.

Do not read Open Data `ActualPlatform` for these rows. Do not add a server route; the app already talks to Metrolinx directly, and the function budget on the live-activity server is tight.

Alternative: scrape the HTML. Rejected because the page fetches this JSON itself.

### Zone and gate use the existing chip wording

Map a non-empty `zone` to a “Zone {letter}” label and a non-empty `gate` to a “Gate {number}” label through the chip formatter that already keeps those prefixes. Omit the chip when the field is null or blank. Show both when both are present.

Rows otherwise match the train board: route badge, destination from `service` (or the first stop name when that is clearer), and the scheduled time. Tapping a row can open trip detail only when the existing bus trip builder can resolve that trip number; if it cannot, the row stays informational. Do not block the board on trip detail.

### The line menu swaps contents with the switch

Trains keeps `ShellHomeLineFilterMenu`. Buses uses a menu in the same header slot whose choices are the distinct route numbers on the loaded board, plus an all-routes row. Matching uses `BusRouteFilterMenu.matches`, so “21” includes “21A”. The Buses tab popover (nearby, favourites) stays on the Buses tab. Each mode keeps its own filter, and switching modes shows the other mode’s all-routes or all-lines choice rather than applying the previous code.

The calendar stays mounted for Trains only. The selected train service day is left as-is while Buses is showing.

### Access does not change

The Union tab remains `unionDepartures`. No new `EntitledFeature`. Ads keep the insertion the train list already uses, on whichever list is on screen.

## Risks / Trade-offs

- [The departures host is undocumented and returned 403 to a default script client] → Isolate the client, send `Accept: application/json`, and if URLSession is rejected, retry once with a normal browser User-Agent. Show Try again. Do not embed a subscription key that is not in the site bundle.
- [GO can rename fields or stop serving the host] → Decode unknown fields as absent zones, and keep trains on Open Data so a bus failure cannot blank the train board.
- [Zones may be posted only near departure, and only at this terminal] → Render whatever the payload contains. Do not invent a zone from a platform number.
- [Arrivals disappear from the Union tab] → Accepted in the proposal. The arrivals sweep can remain in the view model unused; do not delete it in this change.

## Migration Plan

No stored setting records Departures vs Arrivals. Ship the switch as the new default (Trains). Rollback is reverting the tab to the direction menu and ignoring the bus client.

## Open Questions

None that change the spec. Whether URLSession needs a browser User-Agent is checked while building the client.
