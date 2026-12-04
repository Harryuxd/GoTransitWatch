# Station details refinements — 2026-12-03

Implemented requests:

- Audit all 72 source records and preserve full amenities; add Oshawa's official facilities-tab fallback, preserve heated-shelter detail, and retain photo attribution/coverage checks.
- Align the amenities expand label with the amenity text and put its centred chevron in the icon column.
- Remove station weather and its request, the Status now heading, the arrival/departure delay graphs, and the hourly graph.
- Use opposite icon/background colours for close/favourite buttons over photos, with a legible selected favourite state.
- Remove station notice-row unread dots and leading indentation; fade overflowing line chips at the scroll edge.
- View more service notices opens the existing alerts inbox scoped to the station and served lines, not inline expansion. Individual alerts still open full text. Unrelated network alerts must not be marked read by the scoped inbox.
- Keep one Performance section immediately after notices. The latest direction request replaces the duplicate three-hour arrival/departure summary: group observed trains by their confirmed destination (Towards Union, Towards West Harbour, etc.), deduplicating a station call's arrival/departure. Preserve Today/Yesterday/7/30 days and correct singular/plural train labels. Do not infer missing destinations or invent older directional history.
- Centre the station subtitle beneath Service alerts; inset capsule borders so the first/top edges remain intact while trailing overflow fades.
- Validate native source/interaction flows and backend directional deduplication, stage/check the backend and install the combined signed phone build.

Earlier arrival/departure counter and Last 3 hours placement requests are superseded by the single direction-based Performance section. Source snapshots, native audit tests, and the separate station audit report remain the evidence for all-station amenity coverage.

Validation and rollout:

- Native combined run: 10 unit tests and two interaction tests passed; separate West Harbour light-controls/directional-performance UI check passed. Final capsule/subtitle interaction rerun passed (41.488 seconds), including a centred-subtitle geometry assertion; the exported dark screenshot confirms intact capsule borders.
- Backend typecheck and 71 focused tests passed. Read-only retained-data migration rehearsal took 32.128 seconds with zero Redis writes.
- Staged and promoted `dpl_G54GCHL2PxWa9EGiUEpYsdoTRzSk`. Normal cron initialized the direction namespace; public WR response at 2026-12-03T15:52:05.327Z showed four trains towards Union today, nine observed days in the 30-day view, and zero unclassified calls. Other published endpoints included Confederation and Niagara Falls; destination names are never guessed.
- Production official-alert brief route still returns a brief and source references; initial post-promotion error scan returned no errors.
- All 72 photographs pass coverage, attribution, JPEG and SHA-256 checks (24.2 MiB); all-station source audit and regression fixtures cover 72 records.
- String Catalog compilation passed. Existing localization gate remains at 144 missing translations outside this change, with zero specifier/protected-term errors. Agent history export secret scan: zero findings.

Final delivery: the signed combined device build succeeded, was installed on Harry’s iPhone 15 Pro, and launched normally on 2026-12-03. The final visible directional-performance interaction rerun passed (40.770-second test execution); exported screenshots confirm destination groups, singular train count and no graphs. The last alert-sheet run passed with centred subtitle and intact capsule edges. Temporary disk exhaustion and shared Xcode workspace waits were resolved using task-owned cache cleanup and an isolated project copy; source files remain in the shared repository.

Follow-up: removed the photo list’s pull-to-refresh control and set native presentation content interaction to resizing. A downward pull at the top now belongs to the sheet; the existing 30-second data refresh remains. Classic station tabs retain their existing refresh controls.

Further layout refinements: train lines → About → Amenities → Parking → Transit connections → service notices → Performance → Train departures → Bus boarding → contacts and official link → photo credits. Promoted metadata is not repeated below the boarding lists. Stations without a published section omit it. The classic tabs keep their existing section grouping. Station bus buttons and trip-detail bus connections render the same `ShellBusConnectionRow`; station buttons retain their route-in-Search action. Photo-mode bus errors/cached labels no longer ask riders to pull to refresh.

Trip-detail loading now uses `ShellBusJourneySection.Skeleton` for the departure tile strip and full ride card. Tile placeholders share live dimensions and are reused by the departure picker while it loads more choices. The ride placeholder reserves line/destination, a stop rail, endpoint times/platform and collapsed stop-count areas; multi-leg journeys reserve transfer rows. No fabricated times, platforms or service states appear.

Validation of the follow-up layout/skeleton/drag edits: the signed Debug device build succeeded and the combined update was installed/launched on Harry’s iPhone 15 Pro. All three new labels contain seven locales and String Catalog compilation passed. The earlier drag candidate (refresh removal with the presentation preference inside the photo view) did not dismiss in the UI test; the current build places resize/dismiss preferences at the sheet root. Its simulator gesture/order/classic checks could not finish: temporary build folders and simulator devices disappeared during the run, and a fresh device’s install/remote automation subsequently stalled. Those checks are not recorded as passing. Latest successful build products are in Xcode’s `DerivedData/StationDetailsFinal`; the simulator compile also completed before automation stalled. No backend changes were made for these follow-ups.
