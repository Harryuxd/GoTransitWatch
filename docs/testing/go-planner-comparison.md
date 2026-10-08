# GO planner comparison — October 8, 2026

The screenshot fixes use shared iPhone/iPad SwiftUI components. Search and Routes
use `ShellTripListRow`; My Trips uses the same row through `ShellTripReminderRow`.
The revised bus journey, endpoint colors, title shortening, history ordering and
station popover sizing have no iPad-only condition. Verification for this change
ran the focused XCTest suite on iPhone 18 Pro / iOS 27: **63 tests passed, zero failures**, including nine new response/comparison tests.

## Independently verified website results

GO website searches used October 8, 2026, departure at noon, one adult, all modes.
Times below are **original scheduled** times. Realtime times are a separate signal.
The normalized website references are in
`Go Transit-TrackerTests/TestFixtures/go_website_itineraries_20261008.json`.
They are manually recorded website evidence, not API responses.

| Corridor | Website itinerary | Public API comparison |
| --- | --- | --- |
| University of Guelph → Guelph Central bus | Bus 17, 12:34–12:44; live revision 12:38–12:48 | Schedule/Line trip 17321 matches the original 10-minute trip. Tested through BusConnectionPlanner. |
| University of Guelph → Union | Bus 48 12:35–14:05 to Bramalea GO Bus (08041), then KI train from Bramalea (BE) 14:26–15:05 | Journey endpoint's five returned services omit this itinerary. First response instead boards bus 33 at 14:06, transfers at Georgetown and reaches Union 16:35. **Not aligned.** |
| Union → University of Guelph | KI train 12:34–14:05 to Guelph Central (GL), then bus 17 from Guelph Central bus stop (02519) 14:39–14:51 | Journey endpoint's five returned services omit this itinerary. First response boards train 3817 at 12:34, transfers at Brampton to bus 33 and reaches the university 15:20. **Not aligned.** |

Website detail links:

- [Guelph bus + Kitchener train](https://www.gotransit.com/en/plan-your-trip/trip-details?departureTime=12-35&arrivalTime=15-05&departureStopId=14449&arrivalStopId=86388&date=2026-10-08&time=12-00&distance=99453&durationKey=PT2H30M)
- [Kitchener train + Guelph bus](https://www.gotransit.com/en/plan-your-trip/trip-details?departureTime=12-34&arrivalTime=14-51&departureStopId=86388&arrivalStopId=14449&date=2026-10-08&time=12-00&distance=82475&durationKey=PT2H17M)

The full app-equivalent sweep was also verified at `0000`, `0400`, `0800`,
`1200`, `1600` and `2000`, maximum five journeys per request, in both directions.
All 12 requests completed. Across 51 service entries (including repeats across
windows), no bus 48 or bus 17 leg was returned, and neither website itinerary
was present. The normalized audit is saved in
`docs/testing/go-public-journey-day-audit-20261008.json`. This checks the actual
window strategy, rather than inferring a coverage gap from the noon request alone.

## Reproducible API cases

Captured successful public responses (metadata timestamp 2026-10-08 11:38:03):

- `/Schedule/Journey/20261008/00201/UN/1200/5`
- `/Schedule/Journey/20261008/UN/00201/1200/5`

The exact responses are checked in as `journey_verified_00201_UN.json` and
`journey_verified_UN_00201.json`; no API credentials are stored in them.

`JourneyResponseParityTests` calls the same journey resolution and leg-building
functions used by search. It checks all ten captured mixed services, including
two buses + train and two trains + bus, for endpoint fidelity, chronological
leg order, complete intermediate stops, transfers, and arrival times. It also
checks that trains-only resolution rejects a journey whose origin requires a bus.
Existing bus fallback tests cover a three-bus itinerary, direct alternatives,
overnight service and fares.

Passing these unit tests means app conversion agrees with the captured public
responses. It does **not** mean the public Journey endpoint has the same route
coverage as the website. The website comparison tests explicitly classify the
two missing mixed routes as source coverage gaps rather than passing parity.

## Remaining limitation

The existing fallback reconstructs bus-only connections. It cannot recover a
bus + train itinerary missing from Journey responses. Full website alignment
requires supplementing mixed journeys with current bus and rail schedules and
explicit station-to-terminal transfer links, or using an officially supported
planner source with equivalent coverage. The two recorded website itineraries
are regression targets for that work; this change does not fabricate their
missing services or claim they are already returned by the app.
