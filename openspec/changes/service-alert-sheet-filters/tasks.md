# Tasks

## 1. Filtering logic

- [ ] 1.1 Add `AlertSheetFilter` (mode, lineCode, favouritesOnly) and `AlertClassification` (isTrain, isBus, lineCodes, stopCodes, routeCodes), and delete the unused `AlertsFilter` enum
- [ ] 1.2 Build the per-alert classification map when `sortedAlerts` changes (train lines/stations, bus route tags plus the `Route N` title fallback)
- [ ] 1.3 Replace `groupedSections(for:)` with `groupedSections(matching:favourites:)`; keep Recent / Earlier grouping
- [ ] 1.4 Filter planned closures by the same mode, line and favourites rules (hidden under Buses)
- [ ] 1.5 Unit tests from the 2026-11-29 feed: Route 19 bus delay, Stouffville parade (both), untagged closure notice (All only), Danforth favourite, combined Trains + Kitchener + favourites, unread count unchanged

## 2. Sheet UI

- [ ] 2.1 Pinned filter chip row under the Service alerts header: All / Trains / Buses, Line menu (GO line badges, hidden and cleared under Buses), My favourites toggle
- [ ] 2.2 Filter state in `@State` so it resets to All whenever the sheet opens
- [ ] 2.3 Loading state: existing skeleton rows with the filter bar visible; error state unchanged
- [ ] 2.4 Empty states per filter with a Show all alerts button, and the nothing-followed state with a button to choose favourites
- [ ] 2.5 Accessibility: chips expose selected state and labels; Dynamic Type at the largest sizes wraps without clipping
- [ ] 2.6 Check on iPhone, iPad side panel and iPhone Duo layouts

## 3. Localization and docs

- [ ] 3.1 Add the new strings (All, Trains, Buses, Line, My favourites, empty-state copy) to `Localizable.xcstrings` in all 7 locales with translator comments, `needs_review`, line names untranslated, and validate with `xcstringstool`
- [ ] 3.2 Update `memory.md` (Service alerts sheet filters, change log, Last updated)
