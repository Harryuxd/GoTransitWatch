# Saved train schedules

Search, Routes, and the last route shown on My Trains share downloaded train timetables on iPhone and iPad. A successful full-day Journey sweep saves a separate schedule snapshot for the exact origin, destination, service date, and service mode. Train schedules are shared across the regular board and upcoming Search results.

Without internet, a previously downloaded route and date opens immediately. The results show “Saved schedule · Last updated” with the original download date and time. Scheduled departures, arrivals, stops, transfers, and accessibility information remain available. Live platform assignments, delay messages, actual stop times, and passed-stop markers are removed. Tracking still requires internet.

An offline route/date with no saved download explains that a connection is needed to download it. This does not download every route or generate schedules for other dates. Existing cache retention keeps snapshots for up to seven days and removes expired service dates; the shared cache is bounded to 30 route/day entries.

A failed or incomplete Journey sweep cannot overwrite a complete saved schedule or advance its download timestamp. Returning online uses the existing refresh flow to fetch new schedules. A new app build must successfully download a timetable before that timetable is available offline.

Validation includes app restart simulation through separate view models, Search/board cache sharing, scheduled-only offline presentation, missing-download messaging, and failed-refresh timestamp preservation.
