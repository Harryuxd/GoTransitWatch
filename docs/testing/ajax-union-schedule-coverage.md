# Ajax / Union schedule coverage — October 13, 2026

Build 146 reports showed two separate sources of missing departures:

- Union → Ajax: the two-hour Journey sweep queries at 16:00 with a maximum of five itineraries. The captured response contains only three distinct direct departures (16:03, 16:13, 16:23); the other two entries are transfer alternatives. The next sweep starts at 18:00, leaving the rest of the rush-hour trains out.
- Ajax → Union: `/Schedule/Journey/20261013/AJ/UN/1200/5` returns HTTP success with `Services: null`. The next-day midnight query also returns no services. NextService provides a few near-term departures, which explains a board stopping after three trains. A successful HTTP response does not imply complete schedule coverage.

The official GO website was checked for Union → Ajax at 16:30 on October 13. It shows direct trains at 16:23–17:12, 16:33–17:22 and 16:43–17:32. The official GO GTFS feed supplies the same missing departures and the October 14 Ajax → Union timetable.

## Implementation

The existing official GTFS downloader/parser now also reads rail routes (GTFS route type 2), using separate bus/rail date caches. Direct trains serving the requested stops in order are converted to the existing Journey model and merged after OpenData candidates. This retains the current stop, leg, platform and live-status handling, deduplicates matching trip numbers, and covers both gaps without relying on a fixed query interval.

Old saved schedule snapshots have a new suffix so an incomplete build-146 schedule is not reused as the saved full timetable. The loader also checks request identity before applying future-date results, fallback results and platform enrichment; changing the service date immediately invalidates the previous request.

## Fixtures and verification

`go_ajax_rail_gtfs.zip` is a reduced capture of the official GO feed downloaded October 13, 2026: Lakeshore East trips, stop times, route and calendar exceptions for October 13 and 14. `journey_ajax_rush_hour_capped.json` is the recorded OpenData response for `/Schedule/Journey/20261013/UN/AJ/1600/5`.

`AjaxRailScheduleTests` verifies six distinct direct trains at 16:03, 16:13, 16:23, 16:33, 16:43 and 16:53, both days' Ajax → Union schedules beyond the live feed's first three departures, and the real schedule loader with both empty and capped Journey responses. Existing bus GTFS, Journey parity and midnight tests cover shared parsing behavior.

Sources: https://www.gotransit.com/en/plan-your-trip and https://assets.metrolinx.com/raw/upload/Documents/Metrolinx/Open%20Data/GO-GTFS.zip.
