# Tasks

## 1. Union bus departure client

- [x] 1.1 Add a client for `GET /stops/02300/departures` with `transitTypeName=B` and one `pageLimit` that covers the full upcoming list. Decode `busDepartures.items` (`lineCode`, `service`, `tripNumber`, `scheduledTime`, `zone`, `gate`). Verify a fixture from the live payload decodes zone `A` with a null gate, and zone `D` with gate `13`, and treats blank strings as absent.
- [x] 1.2 If the first request is rejected the way a default script client was (HTTP 403), retry once with a browser User-Agent and no subscription key. Verify the retry is covered by a test that does not hit the network, and that a second failure surfaces as a load error.

## 2. Trains / Buses switch

- [x] 2.1 Replace the Departures / Arrivals menu under the Union title with a Trains / Buses switch that opens on Trains. Verify the Union tab no longer starts an arrivals load, and the train board still shows Open Data departures, All lines, and the service-date calendar.
- [x] 2.2 Keep the selected train service day while Buses is showing, and hide the calendar on Buses. Verify switching Buses then back to Trains restores that day.

## 3. Bus board

- [x] 3.1 Show upcoming Union bus rows (route badge, destination, scheduled time) from the new client, refreshed on the live train-board cadence while Buses is visible. Verify a failed refresh keeps the last rows, a first-load failure shows the Union error and Try again, a first load shows the existing skeleton, and an empty payload shows an empty state for no upcoming buses.
- [x] 3.2 Show Zone and Gate through the existing chip formatter only when the payload has them. Verify zone-only, zone-plus-gate, and both-blank fixtures, and that Open Data platform fields are not read for these rows.

## 4. Bus route filter

- [x] 4.1 While Buses is selected, replace All lines with a menu of the route numbers on the loaded board plus an all-routes choice, matched with `BusRouteFilterMenu.matches`. Verify route 21 includes 21A and hides other routes, and that switching from a filtered train line to Buses starts on all routes.

## 5. Copy and project memory

- [x] 5.1 Add the Trains / Buses switch and the all-routes label to the string catalog with translator comments, for en, fr-CA, zh-Hans, zh-Hant, pa, es-MX, and hi. Reuse the existing Zone and Gate strings. Do not translate Union, station names, line names, or route numbers. Verify the new keys exist in `Localizable.xcstrings` for each of those languages.
- [x] 5.2 Update `memory.md` (Union board description, Free vs Pro note that this stays on the Union departures gate, and a change-log bullet) and bump Last updated. Verify the Union section no longer describes a Departures / Arrivals dropdown.
