# Spec Delta

## Purpose

Defines how the Search tab loads trip results for a From → To pair. Riders see trips as soon as any source has them, the rest of the day fills in progressively, and no single slow source can hold the board.

## ADDED Requirements

### Requirement: First trips appear from the fastest source
After a rider confirms a From → To search, the results board SHALL show trips as soon as any source returns at least one. Sources are the saved day, live departures, the next Journey window and the local GTFS planner. The board SHALL NOT wait for the full-day sweep. With a warm cache the first rows SHALL appear within 1.5 s. Pro and grace riders get the full day; free riders get the next-departure preview.

#### Scenario: Bus transfer search
- **WHEN** a Pro rider searches Brantford Bus Terminal → a stop reachable only by transferring buses
- **THEN** the first itinerary found by the local planner appears without waiting for the full-day Journey sweep

#### Scenario: Free rider preview
- **WHEN** a free rider past the grace period searches a corridor
- **THEN** the preview departures appear progressively and the rest of the day stays behind the Pro paywall as today

### Requirement: The rest of the day fills in progressively
While more trips are still loading after the first rows appear, the board SHALL show a "Finding more trips…" row below the last trip. New trips SHALL merge in by departure time without resetting the scroll position or duplicating trips already shown.

#### Scenario: Later trips arrive
- **WHEN** the full-day sweep returns trips after the first rows are on screen
- **THEN** the new trips appear in time order, existing rows keep their position, and the "Finding more trips…" row disappears once loading finishes

### Requirement: Searches have a time budget
After 3 s the board SHALL show whatever trips have been found. A source that has not answered by 12 s SHALL stop holding the search: loading ends and the board shows the final result. Any source that answers later SHALL NOT replace that result.

#### Scenario: One source hangs
- **WHEN** one Journey window request takes 30 s to answer
- **THEN** loading ends by 12 s with the trips from every other source shown

### Requirement: Thin results are explained
When a search ends with two trips or fewer and at least one source failed or timed out, the board SHALL say that GO's schedule returned fewer trips than usual and offer a Retry action that searches again, bypassing cached results. When every source answered and there are genuinely few trips, the board SHALL show them without that message.

#### Scenario: Partial failure
- **WHEN** a search ends with one trip because the Journey sweep timed out
- **THEN** the trip is shown with a note that GO returned fewer trips than usual and a Retry button

#### Scenario: Genuinely sparse corridor
- **WHEN** every source answered and the corridor has one trip left today
- **THEN** the trip is shown with no "fewer trips than usual" note

### Requirement: Reopening a search reuses its results
Returning to a search already loaded today SHALL show its saved results immediately and refresh live times in place, without clearing the board or re-running the full-day sweep. Pull-to-refresh SHALL still re-run every source.

#### Scenario: Back to Search
- **WHEN** a rider opens Trip Details from Search and then closes it
- **THEN** the same results are still shown, with no skeleton and no reload

### Requirement: A single live match is shown
When live departures return any valid match for the searched pair, the board SHALL show it immediately, even if only one trip matches. It SHALL NOT wait for a minimum number of matches or for the schedule search. Later sources merge in around it.

#### Scenario: One live trip
- **WHEN** live departures return exactly one valid trip for the pair before the schedule search finishes
- **THEN** that trip is shown at once with "Finding more trips…" below it

### Requirement: Fares and platforms never hold the board
Trips SHALL be shown, and the loading state SHALL end, without waiting for fare or platform lookups. Fares and platforms SHALL fill into rows already on screen as they arrive.

#### Scenario: Slow fare lookup
- **WHEN** the fare lookup takes 8 s
- **THEN** trips are shown before the fare is known and the fare appears in place once it arrives

### Requirement: Address searches plan once
When a rider searches from or to a place (an address or current location), the itineraries used to pick the best stop pair SHALL be shown as that search's first results. The same pair SHALL NOT be planned a second time before rows appear.

#### Scenario: Current location destination
- **WHEN** a rider searches Brantford Bus Terminal → Current location
- **THEN** the itineraries found while choosing the nearest stops appear as the first results without a second planning pass

### Requirement: A stale schedule feed doesn't block a search
A search SHALL plan with the cached bus schedule feed immediately when it is up to 7 days old, refreshing it in the background. Only when there is no usable cached feed SHALL a search wait for a download, and then within the 12 s search budget.

#### Scenario: Feed is two days old
- **WHEN** the cached bus feed is 2 days old and the rider searches a bus corridor
- **THEN** results come from the cached feed with no wait on the network, and the feed refreshes in the background
