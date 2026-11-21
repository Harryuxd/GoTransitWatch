---
provider: claude
id: 2fd29134-2807-4b42-9950-8ccb8ed8ffbb
handle: g931e0g
title: "Rating popup timing"
branch: release/testflight-1.2
cwd: "/Users/harryoluarry/Go Transit-Tracker"
created: 2026-11-20T22:58:47.074Z
updated: 2026-11-20T23:27:13.036Z
messages: 65
---
# Rating popup timing (claude g931e0g)

cwd: /Users/harryoluarry/Go Transit-Tracker
started: 2026-11-20T22:58:47.074Z
updated: 2026-11-20T23:27:13.036Z

#0 user 2026-11-20 22:58
when does the rating thing popup to users, we need more reviews

#1 -> $ cd "/Users/harryoluarry/Go Transit-Tracker" && grep -rn -i "requestReview\|SKStoreReview\|AppStore.requestReview\|ReviewPrompt\|reviewRequest" --include=*.swift . | grep -v Tests | head -30

#2 <- (eval):1: no matches found: --include=*.swift

#3 -> $ cd "/Users/harryoluarry/Go Transit-Tracker" && grep -rn -i "requestReview\|SKStoreReview\|ReviewPrompt\|reviewRequest" --include='*.swift' . | grep -v Tests | head -30

#4 <- Go Transit-Tracker/Support/LiveActivity/TrainTrackingManager.swift:421: AppStoreReviewPromptCoordinator.shared.handleAppBecameActive() Go Transit-Tracker/Support/LiveActivity/TrainTrackingManager.swift:480: AppStoreReviewPromptCoordinator.s … /Support/Notifications/AppStoreReviewPromptCoordinator.swift:109: guard AppStoreReviewPromptPolicy.shouldPresent(state: state, trigger: trigger) else { return }

#5 -> read /Users/harryoluarry/Go Transit-Tracker/Go Transit-Tracker/Support/Notifications/AppStoreReviewPromptCoordinator.swift

#6 <- 1 // 2 // AppStoreReviewPromptCoordinator.swift 3 // Go Transit-Tracker 4 // 5 // Native App Store review prompt coordinator across high-satisfaction moments: 6 // saving or completing a trip, repeat daily commute checks, setting a reminder … aults.removeObject(forKey: Key.armedTripIdentity) 273 defaults.set(false, forKey: Key.tripFinishedPending) 274 AppStore.requestReview(in: scene) 275 } 276 } 277

#7 assistant 2026-11-20 22:59
The prompt is Apple's standard rating popup (`AppStore.requestReview`), and the logic for it lives in [AppStoreReviewPromptCoordinator.swift](Go Transit-Tracker/Support/Notifications/AppStoreReviewPromptCoordinator.swift).

## When it can show

A user has to pass all of these first:
- They've finished onboarding.
- They haven't seen it in this app version.
- It's been at least **60 days** since the last time ([line 15](Go Transit-Tracker/Support/Notifications/AppStoreReviewPromptCoordinator.swift:15)).
- No paywall or share sheet is on screen.

After that, any one of these moments triggers it:

| Trigger | When |
|---|---|
| **Trip saved** from trip detail | 1.5s after saving |
| **Saved trip reopened**: opening the detail of the trip they last saved to My Trains | 0.9s |
| **Trip finished**: a tracked trip ends | Right away if the app is open, otherwise next time they open it |
| **Reminder set** | 1.5s after |
| **Trip shared** | After the share sheet closes |
| **Repeat commuter**: app opened on 3 different days | 2.5s after opening, but only once they've seen the routes spotlight tour |

There's also a manual "write a review" link in Settings ([SettingsView.swift:341](Go Transit-Tracker/Views/Settings/SettingsView.swift:341)).

## Why you're probably getting few reviews

1. **Apple decides whether the popup actually appears.** It shows at most 3 times a year per user, and never in TestFlight. Our code records "presented" before asking Apple ([lines 267–274](Go Transit-Tracker/Support/Notifications/AppStoreReviewPromptCoordinator.swift:267)). So if Apple holds the popup back, we still start the 60-day wait and that user may never see it.
2. **One try per version, then 60 days.** Most users get exactly one chance, and if it lands at a bad moment it's gone.
3. **The repeat-commuter trigger waits for the spotlight tour.** Users who skip or never reach that tour lose the trigger most likely to fire.

## Changes that would help most

- **Cut the cooldown to ~30 days** and **drop the once-per-version cap.** Apple's own 3-a-year limit already stops spam.
- **Add a soft "Enjoying GO Transit Watch?" card** inside the app, for example after a trip finishes. "Yes" opens the popup or the write-review link; "Not really" opens feedback instead. This reaches people Apple's popup misses and keeps unhappy users out of the App Store.
- **Mention the write-review link more,** for example in the What's New sheet. Opening it doesn't use up any of the popup's yearly limit.
- **Track it in PostHog.** Log an event every time we ask for the popup so you can see how often each trigger fires.

#8 user 2026-11-20 23:11
do we alreaady track it on PostHog?

#9 -> $ cd "/Users/harryoluarry/Go Transit-Tracker" && grep -rn -i "review" --include='*.swift' "Go Transit-Tracker" | grep -i -E "analytic|posthog|capture|track\(" | head; grep -rln -i "posthog" --include='*.swift' "Go Transit-Tracker" | head

#10 <- Go Transit-Tracker/Support/Core/LaunchColdStart.swift Go Transit-Tracker/Support/Core/LegalDocuments.swift Go Transit-Tracker/Views/Shell/ShellTripDetailView.swift Go Transit-Tracker/Views/Shell/TrainWrappedView.swift Go Transit-Tracker/Views/Shell/ShellMapLayer.swift Go Transit-Tracker/Services/AppAnalytics.swift

#11 -> $ cd "/Users/harryoluarry/Go Transit-Tracker" && grep -n -i "review\|rate\|func \|case " "Go Transit-Tracker/Services/AppAnalytics.swift" | head -60; grep -n -B3 -A3 "appStoreWriteReviewURL" "Go Transit-Tracker/Views/Settings/SettingsView.swift"

#12 <- 9: case routes = "routes_screen" 10: case departures = "departures_screen" 11: case myTrains = "my_trains_screen" 12: case union = "union_board_screen" 13: case upExpress = "up_express_screen" 14: case networkMap = "network_map_screen" 15:  …  openURL(AppStoreReviewPromptCoordinator.appStoreWriteReviewURL) 342- } 343- cardDivider 344- actionRow(icon: "questionmark.circle", title: "Terms & Support") {

#13 assistant 2026-11-20 23:11
No, nothing about reviews goes to PostHog right now. [AppAnalytics.swift](Go Transit-Tracker/Services/AppAnalytics.swift) has events for paywalls, trips, reminders, onboarding and Wrapped, but none for the review popup. The "Rate GO Transit Watch" button in Settings ([SettingsView.swift:340](Go Transit-Tracker/Views/Settings/SettingsView.swift:340)) isn't tracked either.

I'd add two events:
- **`review_prompt_requested`**, sent each time we ask Apple for the popup, with which moment triggered it (trip saved, trip finished, reminder set, and so on) and the app version. One caveat: Apple doesn't tell apps whether the popup actually appeared, so this counts requests, not popups seen.
- **`review_link_tapped`**, sent when someone taps the rating button in Settings.

Setting up a PostHog chart of requests by trigger would also tell you whether the 60-day wait is the bottleneck.

Want me to add them?

#14 user 2026-11-20 23:13
ok add it, also trigger review 2 seconds after when user changes routes or search for something or views station details

#15 -> ccd_turn.update_plan {"items":[{"content":"Find route change, search and station detail hooks","status":"in_progress"},{"content":"Add analytics events for review prompt and link","status":"pending"},{"content":"Add new review triggers with 2s delay","status":"pending"},{"content":"Build and run review prompt tests","status":"pending"}],"scope":"continuation"}

#16 <- Plan shown (4 steps).

#17 -> $ cd "/Users/harryoluarry/Go Transit-Tracker/Go Transit-Tracker" && sed -n 100,115p Services/AppAnalytics.swift; sed -n 156,200p Services/AppAnalytics.swift; grep -n "case .wrappedTripTapped" -A6 Services/AppAnalytics.swift; grep -rn "logEvent(\|logScreenView(" --include='*.swift' . | grep -i -E "search|station|route|favorite" | head -20

#18 <- message, level: .info, attributes: ["logger.name": "go_transit_tracker.posthog_export"] ) } static func logScreenView(_ screen: Screen) { #if DEBUG print("[Analytics] ScreenView: \(screen.rawValue)") #endif guard isConfigured, hasConsent el … lytics.logEvent(.tripSaved(source: "station_sheet")) Views/Shell/ShellAddRouteFlow.swift:2364: AppAnalytics.logEvent(.searchDirectOnlyToggled(enabled: enabled))

#19 -> $ cd "/Users/harryoluarry/Go Transit-Tracker/Go Transit-Tracker" && sed -n 249,275p Services/AppAnalytics.swift; echo ----; grep -n "func \(select\|apply\|set\|swap\|change\)[A-Za-z]*\(Route\|Station\|Origin\|Destination\)" -r --include='*.swift' ViewModels Views/Shell Support | head -30; echo ----; grep -n "onAppear\|\.task {" Views/Map/StationDetailSheet.swift | head; echo ----; grep -n "onSubm…

#20 <- #if DEBUG print("[Analytics] Event: \(name)") #endif guard isConfigured, hasConsent else { return } if let logMessage { logPostHogExport(logMessage) } PostHogSDK.shared.capture(name, properties: properties.isEmpty ? nil : properties) } } -- … ination( ---- 136: .task { 538: .task { await loadPerformanceData() } 545: .task { await loadPerformanceData() } 554: .task { await loadPerformanceData() } ----

#21 -> $ cd "/Users/harryoluarry/Go Transit-Tracker/Go Transit-Tracker" && sed -n 940,975p ViewModels/ViewModels.swift; sed -n 1115,1150p ViewModels/ViewModels.swift; echo ----; sed -n 125,150p Views/Map/StationDetailSheet.swift; echo ----; sed -n 480,570p Views/Shell/ShellSearchView.swift; grep -n "searchText\|query" Views/Shell/ShellSearchView.swift | head -20

#22 <- } /// Warm the same model later adopted by the Routes sheet behind the splash. func prepareLaunchRoute(from: GOStation, to: GOStation) async { configureInitialServiceMode(.trains) selectRoute(from: from, to: to) await loadTripsTask?.value } … ode: lineCode, stations: lineCode.map { GOStation.stationsAlongLine($0) } ?? []) } /// Consumes the Add Route flow's one-shot date override, if the rider picked

#23 -> $ cd "/Users/harryoluarry/Go Transit-Tracker/Go Transit-Tracker" && grep -rn "recordShellHomeRouteChoice" --include='*.swift' . ; echo ----; grep -n "searchText\|query\b\|\.searchable\|onSubmit\|TextField(" Views/Shell/ShellAddRouteFlow.swift | head -20; echo ----; grep -rn "StationDetailSheet(" --include='*.swift' . | head

#24 <- App/AppSettings.swift:586: func recordShellHomeRouteChoice() { Views/Shell/ShellSearchView.swift:327: settings.recordShellHomeRouteChoice() Views/Shell/ShellSearchView.swift:496: settings.recordShellHomeRouteChoice() Views/Shell/ShellSearch … onDetailSheet(station: station, appearance: .shellLight) Views/Shell/ShellMainTabChrome.swift:804: StationDetailSheet(station: station, appearance: .shellLight)

#25 -> $ cd "/Users/harryoluarry/Go Transit-Tracker/Go Transit-Tracker" && sed -n 315,332p Views/Shell/ShellSearchView.swift; echo ----; sed -n 240,300p Views/Shell/ShellAddRouteFlow.swift; sed -n 360,430p Views/Shell/ShellAddRouteFlow.swift; grep -n "func \|onComplete\|onPick\|onFinish\|completion" Views/Shell/ShellAddRouteFlow.swift | sed -n 1,80p

#26 <- ShellHomeRouteSelectors( fromStation: fromStation, toStation: toStation, lineScopeCode: selectedLineCode, userLocation: location.userLocation, preferNearby: settings.preferNearbyStations, onPickFrom: { picked in hasManuallyChangedFromThisSe … : private func routeRowTitle(_ route: ShellRouteEntry) -> String { 2537: private func stopRow(_ entry: GOStopEntry, action: @escaping () -> Void) -> some View {

#27 assistant 2026-11-20 23:13
Found the hooks: route picks in the Routes screen, the search flow's `commitRoute`, and the station sheet. Checking `commitRoute` next, then I'll write the changes.

#28 -> $ cd "/Users/harryoluarry/Go Transit-Tracker/Go Transit-Tracker" && sed -n 155,210p Views/Shell/ShellAddRouteFlow.swift; grep -n "commitRoute(" -r --include='*.swift' . | head; sed -n 586,592p App/AppSettings.swift; ls ../Go\ Transit-TrackerTests | grep -i review

#29 <- @Published var serviceMode: RouteServiceMode = .both @Published private(set) var isEditingFrom = false @Published private(set) var result: ResultContext? /// Shown as an editable chip once From + To are committed. @Published var selectedDat … er choice. private static func inferPriorShellHomeRouteChoice(from: String?, to: String?) -> Bool { AppStoreReviewPromptPolicyTests.swift FreePreviewTests.swift

#30 -> ccd_turn.update_plan {"advance":true}

#31 <- Plan updated: step 2 of 4 is in progress.

#32 -> $ cd "/Users/harryoluarry/Go Transit-Tracker/Go Transit-Tracker" && python3 - <<'EOF' p='Services/AppAnalytics.swift' s=open(p).read() s=s.replace(""" case wrappedTripTapped(rank: Int) """,""" case wrappedTripTapped(rank: Int) case reviewPromptRequested(trigger: String, appVersion: String?) case reviewLinkTapped(source: String) """,1) s=s.replace(""" name = "wrapped_trip_tapped" properties["rank"…

#33 <- Services/AppAnalytics.swift:139: case reviewPromptRequested(trigger: String, appVersion: String?) Services/AppAnalytics.swift:140: case reviewLinkTapped(source: String) Services/AppAnalytics.swift:249: case .reviewPromptRequested(let trigge … /AppAnalytics.swift:254: case .reviewLinkTapped(let source): Views/Settings/SettingsView.swift:341: AppAnalytics.logEvent(.reviewLinkTapped(source: "settings"))

#34 assistant 2026-11-20 23:13
Now the coordinator: new triggers, 2-second delay, and logging the trigger name when we ask Apple.

#35 -> ccd_turn.update_plan {"advance":true}

#36 <- Plan updated: step 3 of 4 is in progress.

#37 -> $ cd "/Users/harryoluarry/Go Transit-Tracker/Go Transit-Tracker" && python3 - <<'EOF' p='Support/Notifications/AppStoreReviewPromptCoordinator.swift' s=open(p).read() def r(old,new): global s assert old in s, old s=s.replace(old,new,1) r("""// or sharing a trip — capped""","""// sharing a trip, changing routes, searching, or viewing a station — capped""") r(""" case tripShared } """,""" case trip…

#38 <- 3:--- a/Go Transit-Tracker/Views/Shell/ShellSearchView.swift 4:+++ b/Go Transit-Tracker/Views/Shell/ShellSearchView.swift 7:+ navigation.isShowingWhatsNew ? "whatsnew" : "nowhatsnew", 11:- entitlementManager.presentedPaywallSource == nil, s … ementManager 33:+ return { manager.presentPaywall(source: .favoriteRoutes, bypassSessionLimit: true) } 34:+ } 35:+ 36:+ private func presentFavoritesPaywall() {

#39 -> $ cd "/Users/harryoluarry/Go Transit-Tracker/Go Transit-Tracker" && grep -n -B1 "registerRouteChanged" Views/Shell/ShellSearchView.swift

#40 <- 327- settings.recordShellHomeRouteChoice() 328: AppStoreReviewPromptCoordinator.shared.registerRouteChanged() -- 497- settings.recordShellHomeRouteChoice() 498: AppStoreReviewPromptCoordinator.shared.registerRouteChanged() -- 547- settings. … PromptCoordinator.shared.registerRouteChanged() -- 559- settings.recordShellHomeRouteChoice() 560: AppStoreReviewPromptCoordinator.shared.registerRouteChanged()

#41 assistant 2026-11-20 23:14
Fixing one indent, then adding tests and building.

#42 -> $ cd "/Users/harryoluarry/Go Transit-Tracker/Go Transit-Tracker" && sed -i '' '328s/^ Ap/ Ap/' Views/Shell/ShellSearchView.swift && sed -n 326,329p Views/Shell/ShellSearchView.swift; grep -n "func test\|reminderCreated\|tripShared" "../Go Transit-TrackerTests/AppStoreReviewPromptPolicyTests.swift" | head -30; tail -5 "../Go Transit-TrackerTests/AppStoreReviewPromptPolicyTests.swift"

#43 <- toStation = picked settings.recordShellHomeRouteChoice() AppStoreReviewPromptCoordinator.shared.registerRouteChanged() syncRouteViewModel() 5: func testTripDetailAndTripSavedAllowedWhenArmed() { 19: func testFinishRequiresPendingFlag() { 39 … cy.shouldPresent(state: twoDays, trigger: .tripShared) XCTAssertTrue( AppStoreReviewPromptPolicy.shouldPresent(state: threeDays, trigger: .repeatCommuter) ) } }

#44 -> $ cd "/Users/harryoluarry/Go Transit-Tracker" && python3 - <<'EOF' p='Go Transit-TrackerTests/AppStoreReviewPromptPolicyTests.swift' s=open(p).read() idx=s.rstrip().rfind('}') s=s[:idx]+""" func testBrowsingTriggersRespectVersionAndCooldown() { let fresh = AppStoreReviewPromptPolicy.State( hasPresented: false, armedTripIdentity: nil, tripFinishedPending: false, currentVersion: "1.2" ) let already…

#45 -> ccd_turn.update_plan {"advance":true}

#46 <- Schemes: Go Transit-Tracker Go Transit-Tracker Widgets GoTransitNotificationService == Devices == -- iOS 27.0 -- Tour QA iPhone 18 Pro (8821AFC6-8F77-415F-BE83-FF7E71AAE9C3) (Booted) -- iOS 27.1 -- -- watchOS 27.0 --

#47 <- Plan updated: step 4 of 4 is in progress.

#48 -> $ cd "/Users/harryoluarry/Go Transit-Tracker" && xcodebuild test -project "Go Transit-Tracker.xcodeproj" -scheme "Go Transit-Tracker" -destination "id=8821AFC6-8F77-415F-BE83-FF7E71AAE9C3" -only-testing:"Go Transit-TrackerTests/AppStoreReviewPromptPolicyTests" 2>&1 | grep -E "error:|Test Case.*(passed|failed)|TEST (SUCCEEDED|FAILED)|BUILD FAILED" | head -30

#49 user 2026-11-20 23:22
Yes, clear it

#50 -> $ rm -rf ~/Library/Developer/Xcode/DerivedData/* && df -h /System/Volumes/Data | tail -1

#51 <- /dev/disk3s1 460Gi 418Gi 6.6Gi 99% 4.5M 69M 6% /System/Volumes/Data

#52 assistant 2026-11-20 23:22
Cleared it, which freed 6.6 GB. That's tight for this project but should be enough for one build. Building and running the tests now.

#53 -> $ cd "/Users/harryoluarry/Go Transit-Tracker" && xcodebuild test -project "Go Transit-Tracker.xcodeproj" -scheme "Go Transit-Tracker" -destination "id=8821AFC6-8F77-415F-BE83-FF7E71AAE9C3" -only-testing:"Go Transit-TrackerTests/AppStoreReviewPromptPolicyTests" 2>&1 | grep -E "error:|Test Case.*(passed|failed)|TEST (SUCCEEDED|FAILED)|BUILD FAILED|Executed" | head -30; df -h /System/Volumes/Data | …

#54 <- xcodebuild: error: Could not resolve package dependencies: /dev/disk3s1 460Gi 418Gi 6.4Gi 99% 4.5M 67M 6% /System/Volumes/Data

#55 -> $ cd "/Users/harryoluarry/Go Transit-Tracker" && xcodebuild -resolvePackageDependencies -project "Go Transit-Tracker.xcodeproj" -scheme "Go Transit-Tracker" 2>&1 | tail -15

#56 <- Command line invocation: /Applications/Xcode.app/Contents/Developer/usr/bin/xcodebuild -resolvePackageDependencies -project "Go Transit-Tracker.xcodeproj" -scheme "Go Transit-Tracker" Resolve Package Graph Creating working copy of package ‘ … Developer/Xcode/DerivedData/Go_Transit-Tracker-gmyjbtarudrppnfltpgqyuuzjjex/SourcePackages/checkouts/GoogleUtilities/Package.swift doesn't exist in file system)

#57 assistant 2026-11-20 23:22
Package checkout got stuck halfway, probably because my first build attempt left it half-resolved. Clearing that one folder and retrying.

#58 -> $ cd "/Users/harryoluarry/Go Transit-Tracker" && rm -rf ~/Library/Developer/Xcode/DerivedData/Go_Transit-Tracker-*/SourcePackages && xcodebuild -resolvePackageDependencies -project "Go Transit-Tracker.xcodeproj" -scheme "Go Transit-Tracker" 2>&1 | grep -E "error|resolved source packages" | head -5; pgrep -l Xcode

#59 <- resolved source packages: GoogleUserMessagingPlatform, abseil, gRPC, Firebase, GTMSessionFetcher, InteropForGoogle, AppCheck, PostHog, GoogleAdsOnDeviceConversion, leveldb, GoogleUtilities, GoogleDataTransport, nanopb, GoogleMobileAds, Promises, GoogleAppMeasurement, Lottie 24437 Xcode 78620 com.apple.dt.Xc 84985 com.apple.dt.Xc

#60 -> $ cd "/Users/harryoluarry/Go Transit-Tracker" && xcodebuild test -project "Go Transit-Tracker.xcodeproj" -scheme "Go Transit-Tracker" -destination "id=8821AFC6-8F77-415F-BE83-FF7E71AAE9C3" -only-testing:"Go Transit-TrackerTests/AppStoreReviewPromptPolicyTests" 2>&1 | grep -E "error:|Test Case.*(passed|failed)|TEST (SUCCEEDED|FAILED)|BUILD FAILED|Executed" | head -30; df -h /System/Volumes/Data | …

#61 <- ** TEST SUCCEEDED ** /dev/disk3s1 460Gi 422Gi 7.3Gi 99% 4.6M 77M 6% /System/Volumes/Data

#62 -> ccd_turn.wrap_up {"recap":"The app builds and the review prompt tests pass with the new triggers (route change, search, station details, each after 2s) and the two PostHog events. Your disk still has only 7.3 GB free. Nothing is committed."}

#63 <- Nothing is pending, so the app draws no box; the recap is the session's status. Your closing message is your answer to the user: write it now, as the last thing you say this turn.

#64 assistant 2026-11-20 23:27
I cleared Xcode's DerivedData. The app now builds and the review prompt tests pass, including the two new ones.

So these are working now:
- **New triggers:** the review popup can now show 2 seconds after someone changes their route, completes a search, or opens a station's details. The existing limits still apply: once per app version, 60 days between asks, and only after onboarding.
- **PostHog tracking:** `review_prompt_requested` records each time we ask Apple for the popup and which of these moments set it off. `review_link_tapped` records taps on the rating button in Settings.

I haven't run the app to watch the popup appear. That wouldn't prove much anyway, since Apple's popup doesn't behave the same in TestFlight as in the App Store. Once 1.2 is out, the PostHog events will show which triggers actually fire. Nothing is committed yet.

Your disk is still nearly full, with only 7.3 GB free. The next build may run out again, so it's worth freeing some space soon.
