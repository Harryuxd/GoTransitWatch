# Tasks

## 1. Settings, planner access and analytics

- [ ] 1.1 Confirm the uncommitted edits in the shell files are committed or finished; verify `git status` shows no unrelated changes in the files this change touches
- [x] 1.2 Add the saved bus pair to `AppSettings` and verify a unit test shows it survives a reload and leaves the train pair unchanged
- [x] 1.3 Add `ignoresFreeTripLimit` to `GoViewModel` at both limit checks and verify unit tests cover the capped and uncapped cases
- [x] 1.4 Add `Screen.buses`, the Buses trip source and `busPairChosen`; verify a unit test shows the event carries no stop data

## 2. Buses board

- [ ] 2.1 Build `ShellBusesView` with header, free date picker, From/To stop search and swap; verify choosing, swapping and same-stop handling in the simulator
- [x] 2.2 Restore the saved pair, including missing stops; verify with a unit test
- [x] 2.3 Add the bus rows section (bus and mixed trips only, sorted, paged); verify a unit test excludes train-only trips
- [ ] 2.4 Add prompt, loading, next-service-day, empty, error and offline states; verify each in the simulator
- [ ] 2.5 Add ad rows; verify with test ads that free riders see them, Pro riders don't, unfilled slots leave no gap, and no ad is shared between two live tabs
- [x] 2.6 Wire trip detail, swipe to save and the bus map corridor; verify a free rider gets the saved-trips paywall on save
- [ ] 2.7 Mask stops, search and map in replays; verify in a recorded replay that none are readable
- [ ] 2.8 Start and stop refresh with tab visibility; verify no Buses requests are logged while another tab is selected

## 3. UP Express in Routes

- [ ] 3.1 Add the optional UP Express entry to `ShellHomeLineFilterMenu`; verify it shows on Routes and not on Union
- [ ] 3.2 Embed `ShellUPExpressView` in Routes with the line menu and `isActive`; verify loading, empty and error states, the date paywall and the hidden favourite star
- [ ] 3.3 Return to GO trains from All lines, a line or a favourite, keeping the earlier pair; verify in the simulator, including after relaunch
- [ ] 3.4 Stop the hidden board's refresh and hand the map over; verify only the visible board's requests are logged
- [x] 3.5 Point `presentUPExpress()` at Routes and clear the flag in `openRoute`; verify with unit tests for both

## 4. Tab swap

- [x] 4.1 Replace `ShellTab.upExpress` with `.buses` in both tab views, navigation, analytics and detents, and drop the UP prewarm; verify the app builds and no `isPresentingUPExpressTab` remains
- [x] 4.2 Update `FreeTierPaywallUITests` and `SnapshotUITests`; verify both run green and that Buses shows no Get Pro button
- [ ] 4.3 Check iPad, side panel, iPhone Duo closed and open, light and dark, large text and VoiceOver; verify with screenshots

## 5. Text and docs

- [ ] 5.1 Add and translate new strings in all 7 languages per TRANSLATION.md, keeping names untranslated and the "Buses" tab label short; verify `xcstringstool` passes and labels fit
- [ ] 5.2 Add the What's New note that UP Express moved to Routes; verify it shows once after updating
- [x] 5.3 Update App Store copy, localizations and review notes that mention the UP Express tab; verify a search finds no stale mention
- [x] 5.4 Update `memory.md` (tabs, Free vs Pro including the stale two-trip cap, change log, Last updated); verify it matches the shipped behaviour

## 6. Bus Live Activity

- [x] 6.1 Shorten the Lock Screen leave time so it is never cut off; verify with a rendered 1 h 58 min card on a 393-point-wide screen
- [ ] 6.2 Show time left in the compact Island when the bus gate is unknown; verify known-gate, unknown-gate and train cases with a unit test or render
- [x] 6.3 Update `memory.md` for both; verify it matches the shipped behaviour

## 7. Integration

- [ ] 7.1 Run the full unit and UI test suites and verify they pass
- [ ] 7.2 Walk every spec scenario in the simulator as a free and a Pro rider; verify each matches
