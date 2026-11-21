---
provider: claude
id: 9e608e44-bc36-47eb-b78b-2d5ce36ffec5
handle: nhb716x
title: "Combined trip transit time display"
branch: release/testflight-1.0
cwd: "/Users/harryoluarry/Go Transit-Tracker"
created: 2026-10-21T23:40:50.160Z
updated: 2026-10-21T23:46:31.689Z
messages: 32
---
# Combined trip transit time display (claude nhb716x)

cwd: /Users/harryoluarry/Go Transit-Tracker
started: 2026-10-21T23:40:50.160Z
updated: 2026-10-21T23:46:31.689Z

#0 user 2026-10-21 23:40
SO theres 2 screenshots
One of the island showing the platform and Train line when doing combined trips in the app. I think instead of the train icon and KI, we should the time the initial transit method is leaving, like we already do for trains. and it turns to the train icon and the ring of progress like train and the progress ring.
In the other screenshot with the soccer ball in the main island and the train icon in the smaller circle part of the island, we should show the time until boarding there if thats the state or the train in the ring of progress of the trip. do the same for regualr train trips too instead of us just seeing a train icon

#1 -> $ cd "/Users/harryoluarry/Go Transit-Tracker" && grep -rl "DynamicIsland" --include=*.swift . | grep -v node_modules

#2 <- (eval):1: no matches found: --include=*.swift

#3 -> $ cd "/Users/harryoluarry/Go Transit-Tracker" && grep -rl "DynamicIsland" --include='*.swift' . | grep -v node_modules

#4 <- Go Transit-Tracker/Views/Onboarding/OnboardingDynamicIslandPill.swift GoTransitTrackerWidgets/TripReminderLiveActivity.swift .claude/worktrees/cranky-noyce-d48ecd/Go Transit-Tracker/Views/Onboarding/OnboardingDynamicIslandPill.swift .claude … ransit-Tracker/Views/Onboarding/OnboardingDynamicIslandPill.swift .claude/worktrees/hopeful-mendel-d12e9b/GoTransitTrackerWidgets/TripReminderLiveActivity.swift

#5 -> $ cd "/Users/harryoluarry/Go Transit-Tracker" && wc -l GoTransitTrackerWidgets/TripReminderLiveActivity.swift && grep -n "compactLeading\|compactTrailing\|minimal\|func \|struct \|private var \|case " GoTransitTrackerWidgets/TripReminderLiveActivity.swift | head -150

#6 <- 5445 GoTransitTrackerWidgets/TripReminderLiveActivity.swift 34:struct TripReminderLiveActivityWidget: Widget { 42:private func tripReminderLiveActivityConfiguration() -> ActivityConfiguration<TripReminderActivityAttributes> { 65: } compactL … 48: private var accessibilityLabel: String { 2660:private struct LiveActivityFooterRow: View { 2680:private struct LiveActivityTrainApproachProgressLine: View {

#7 -> $ cd "/Users/harryoluarry/Go Transit-Tracker" && sed -n 30,100p GoTransitTrackerWidgets/TripReminderLiveActivity.swift

#8 -> $ cd "/Users/harryoluarry/Go Transit-Tracker" && grep -n "struct LiveActivityCompact\|struct LiveActivityMinimal\|LiveActivityCompactTrailing\|LiveActivityCompactLeading\|LiveActivityMinimalView" GoTransitTrackerWidgets/*.swift

#9 <- // MARK: - Widget /// Lock Screen + Dynamic Island + CarPlay / Watch (`ActivityFamily.small`, iOS 18+). struct TripReminderLiveActivityWidget: Widget { var body: some WidgetConfiguration { tripReminderLiveActivityConfiguration() .supplement … ipLiveActivityPresentationView: View { let attributes: TripReminderActivityAttributes let state: TripReminderActivityAttributes.ContentState var isStale = false

#10 <- GoTransitTrackerWidgets/TripReminderLiveActivity.swift:67: LiveActivityCompactLeading( GoTransitTrackerWidgets/TripReminderLiveActivity.swift:2825:private struct LiveActivityCompactLeading: View { GoTransitTrackerWidgets/TripReminderLiveActivity.swift:2905:private struct LiveActivityCompactDepartureCountdown: View {

#11 -> $ cd "/Users/harryoluarry/Go Transit-Tracker" && sed -n 2680,3100p GoTransitTrackerWidgets/TripReminderLiveActivity.swift

#12 <- private struct LiveActivityTrainApproachProgressLine: View { let state: TripReminderActivityAttributes.ContentState let fromCode: String let toCode: String /// Boarding station display name for VoiceOver (“8.5 km to Brampton”). let fromName … ivityAttributes.ContentState, toCode: String ) -> Bool { LiveActivityStopProgress.passengerCodesMatch(state.atStationCode, toCode) && state.isInMotion != true }

#13 assistant 2026-10-21 23:41
Found the Island code in `TripReminderLiveActivity.swift`. Now checking the journey-leg model so combined trips can count down to the first leg's departure.

#14 -> $ cd "/Users/harryoluarry/Go Transit-Tracker" && grep -rn "struct TripLiveActivityJourneyLeg\|enum TripLiveActivityJourneyProgress\|struct TripLiveActivityJourneyProgress" --include='*.swift' . | grep -v worktrees

#15 <- Go Transit-Tracker/Shared/TripReminderModels.swift:1381:nonisolated struct TripLiveActivityJourneyLeg: Codable, Hashable { Go Transit-Tracker/Shared/TripReminderModels.swift:1397:nonisolated enum TripLiveActivityJourneyProgress {

#16 -> $ cd "/Users/harryoluarry/Go Transit-Tracker" && sed -n 1375,1480p "Go Transit-Tracker/Shared/TripReminderModels.swift"

#17 <- "\(count) stop\(count == 1 ? "" : "s")" } } /// Stable, compact journey metadata available to the widget even when the app is suspended. /// Parallel arrays avoid repeating field names for every bus stop in ActivityKit's payload. nonisolate … erHandoff { return serverHandoff } guard let observedAt else { return now.addingTimeInterval(-1) } let expiry = observedAt.addingTimeInterval(freshnessInterval)

#18 assistant 2026-10-21 23:41
Plan: one shared resolver decides "countdown vs. progress ring", used by both the compact leading slot and the minimal circle, so combined and train-only trips behave the same.

#19 -> $ cd "/Users/harryoluarry/Go Transit-Tracker" && grep -n "vehicleSymbol" -r --include='*.swift' "Go Transit-Tracker/Shared" GoTransitTrackerWidgets | head; grep -n "LiveActivityCompactDepartureCountdown\|liveActivityCompactJourneyProgress(" GoTransitTrackerWidgets/*.swift

#20 <- Go Transit-Tracker/Shared/TripReminderModels.swift:441: var vehicleSymbol: String { isBus ? "bus.fill" : "tram.fill" } GoTransitTrackerWidgets/TripReminderLiveActivity.swift:88: Image(systemName: context.attributes.vehicleSymbol) GoTransitT … truct LiveActivityCompactDepartureCountdown: View { GoTransitTrackerWidgets/TripReminderLiveActivity.swift:2936:private func liveActivityCompactJourneyProgress(

#21 -> $ cd "/Users/harryoluarry/Go Transit-Tracker" && grep -rn "journeyLegs" --include='*.swift' "Go Transit-Tracker" GoTransitTrackerWidgets | grep -v "^.*worktrees" | head -30

#22 <- Go Transit-Tracker/ViewModels/ViewModels.swift:623: let journeyLegs: [JourneyLeg]? Go Transit-Tracker/ViewModels/ViewModels.swift:645: journeyLegs: [JourneyLeg]? = nil, Go Transit-Tracker/ViewModels/ViewModels.swift:665: self.journeyLegs =  … ift:242: journeyLegs: legs Go Transit-Tracker/Support/Transit/TripDetailJourney.swift:8: let legs = trip.journeyLegs.flatMap { $0.isEmpty ? nil : $0 } ?? stored

#23 assistant 2026-10-21 23:41
Now writing the change.

#24 -> $ cd "/Users/harryoluarry/Go Transit-Tracker" && python3 - <<'EOF' p = "GoTransitTrackerWidgets/TripReminderLiveActivity.swift" s = open(p).read() start = s.index("/// Compact Island leading: trip progress ring around the tram (whole-journey arc).") end = s.index("/// 0…1 journey fill for the compact ring") new = '''/// What the Island's small slots show: time until boarding, then the trip ring. …

#25 <- GoTransitTrackerWidgets/TripReminderLiveActivity.swift:88: LiveActivityMinimalView(

#26 assistant 2026-10-21 23:41
Builds next.

#27 -> $ cd "/Users/harryoluarry/Go Transit-Tracker" && xcodebuild -list -project "Go Transit-Tracker.xcodeproj" 2>/dev/null | sed -n '/Schemes/,$p'

#28 <- Schemes: GO Transit Watch Watch App GO Transit Watch Watch App (Notification) Go Transit-Tracker Go Transit-Tracker Widgets GoTransitNotificationService GoTransitWatchWidgets

#29 -> $ cd "/Users/harryoluarry/Go Transit-Tracker" && xcodebuild -project "Go Transit-Tracker.xcodeproj" -scheme "Go Transit-Tracker Widgets" -destination 'generic/platform=iOS Simulator' -derivedDataPath /private/tmp/claude-501/-Users-harryoluarry-Go-Transit-Tracker/9e608e44-bc36-47eb-b78b-2d5ce36ffec5/scratchpad/dd build 2>&1 | grep -E "error:|warning: .*TripReminderLiveActivity|BUILD" | head -20

#30 <- -fobjc-arc -fmodules -gmodules '-fmodules-cache-path=/tmp/claude-501/-Users-harryoluarry-Go-Transit-Tracker/9e608e44-bc36-47eb-b78b-2d5ce36ffec5/scratchpad/dd/ModuleCache.noindex' '-fmodule-name=PHPLCrashReporter' -fpascal-strings -O0 -DSWI … code.app/Contents/Developer/Platforms/iPhoneSimulator.platform/Developer/SDKs/iPhoneSimulator27.1.sdk/Developer/Library/Frameworks -DXcode ** BUILD SUCCEEDED **

#31 assistant 2026-10-21 23:46
I made the change and the widget target builds. I haven't seen it on a simulator or device yet, so check it on your next real trip.

**Combined trips (first screenshot):** the left side of the Island no longer shows the tram icon and "KI". Before you board, it counts down to when the first vehicle leaves ("12 min", "1h 5m"), the same way regular train trips already do. Once that vehicle leaves, it switches to the progress ring with that vehicle's icon inside (bus or train, whichever leg you're on). The ring tracks the whole trip, from first boarding to final arrival. The yellow platform pill on the right hasn't changed.

**Small circle when another app has the main Island (second screenshot):** this applies to combined and regular train trips alike. Instead of a static train icon, the circle shows a short countdown before boarding ("32m", "1h5", "Now"). After you've left, it shows the same progress ring with the vehicle icon inside.

Three things to know:
- **Transfers:** between legs of a combined trip, the Island counts down to the next vehicle's departure rather than showing the ring. You didn't ask for this, but it seemed like the most useful thing to show while you wait at a transfer. It's easy to change if you'd rather keep the ring there.
- **Short labels:** the small circle only fits about three characters, which is why it uses "32m" and "1h5" instead of the longer "32 min" and "1h 5m".
- **Timing source:** combined trips use the scheduled time for each leg, the same times the rest of the combined-trip display already uses. If the train is running late, the countdown won't reflect that. Regular train trips still use the live departure time.

The code is all in [TripReminderLiveActivity.swift](GoTransitTrackerWidgets/TripReminderLiveActivity.swift). Both Island spots now share one rule for when to show the countdown and when to show the ring. I haven't committed anything.
