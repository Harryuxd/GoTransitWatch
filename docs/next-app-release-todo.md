# Next app release: findings to fix

Code changes for these items landed on 2026-11-12 for the next app update. Device and real-terminal checks below are still open.

## Bus gates — audited November 10, 2026

The app uses real Metrolinx NextService `ActualPlatform` / `ScheduledPlatform` fields and trip schedule `Track.Actual` / `Track.Scheduled`. These are optional; schedule values are not proof of a live gate assignment. Rail corridor default platforms are already excluded for numeric bus routes (`StationDefaultPlatforms.defaultPlatform`).

Live checks around 11:30 a.m. Toronto:

- Union Station Bus Terminal (`02300`): 10 NextService rows, every actual and scheduled platform empty.
- Brampton bus terminal (`00221`): five rows, actual platforms empty and scheduled platforms `*` (unknown).
- Trip 16381's schedule: checked origin and following stops; no track/gate values in those sampled rows.
- Trip 33362's schedule: stop `00296` has scheduled track/gate `9`, actual empty. This is a scheduled gate, not confirmed live data.

### Priority 1: accept stop codes on flat NextService rows

- [x] Fix `JourneyBoardingPlatforms.load`: it requires `NextService.StopCode == boarding stop`, but current flat responses omit envelope StopCode and include it on each `Lines` row. This discards live rows, including valid bus gates, before resolving the boarding leg.
- [x] Accept rows whose own StopCode matches; allow a missing row StopCode only when the envelope identifies the boarding stop. Reject explicit mismatches and unidentified rows.
- [x] Keep matching trip number and service date; never borrow a gate from another bus, stop, connection, or day.
- [x] Add tests for flat bus responses, nested responses, mismatched/unknown stops, actual-versus-scheduled precedence, and blank/`*` gate values.

### Priority 2: consistent gate chips and provenance

- [x] In the map station bus connection row, replace `Platform {value}` with the shared bus `ShellPlatformChip(..., isBus: true)` or consistent Gate/Bay terminology.
- [x] Check `ShellTripBusConnectionsSection` (currently `Bay {value}`) against journey details (Gate); consistently show scheduled status without presenting a scheduled value as confirmed.
- [ ] Verify pending, actual assigned, scheduled, changed, cached/stale, and unavailable gates at Union and a second terminal.
- [ ] Confirm a blank live field remains unknown; don't fabricate terminal gates using rail defaults or numeric stop identifiers.

Release validation should include focused simulator tests and real-device checks with fresh Metrolinx data. Current feed samples establish limited gate coverage at the checked terminals, not an absence of gate data across the GO network.

## PostHog session replays can't play — found November 10, 2026

Every recording in PostHog says "This recording can't be played" because the first full-screen snapshot never arrives. Cause: `AppAnalytics.swift` sets `sessionReplayConfig.screenshotMode = false` (wireframe mode). In posthog-ios 3.92.0, `PostHogReplayIntegration.snapshot()` returns early on every frame when the window's root controller is a `UIHostingController` ("SwiftUI snapshot not supported, enable screenshotMode"). The app is SwiftUI, so no snapshot is ever generated; only touches and metadata upload.

- [x] Set `config.sessionReplayConfig.screenshotMode = true` in `AppAnalytics.configureIfNeeded()`. Keep `maskAllTextInputs`, `maskAllImages`, and `maskAllSandboxedViews` on; in screenshot mode they mask SwiftUI text and images.
- [x] Add `.postHogMask()` (needs `import PostHog`) to the `Map` in `ShellMapLayer.swift`. It shows `UserAnnotation()`, so screenshots would otherwise capture the rider's precise location, which the privacy policy says is never sent.
- [x] Check other screens for anything screenshot mode would expose unmasked (other maps, custom `Canvas`/drawn content, Live Activity previews); mask with `.postHogMask()` as needed. The trip detail map is masked too; static corridor maps are images (masked by `maskAllImages`).
- [x] Update the replay wording from "a wireframe of the app's layout with all text and images masked" to describe masked screen captures (text, images, and maps masked) in `LegalDocuments.swift`, `site/web/legal/privacy/index.html`, and `docs/app-store/privacy-policy.md`. **Still to do:** recheck the App Store privacy questionnaire answers.
- [ ] Verify on a device: record a session, confirm it plays in PostHog, and confirm text, images, and the map are masked.
