import Foundation
import PostHog

/// Configures the shared PostHog client and declares app-specific analytics events.
enum AppAnalytics {
    static let consentKey = "privacy.analyticsConsent"

    enum Screen: String {
        case routes = "routes_screen"
        case departures = "departures_screen"
        case myTrains = "my_trains_screen"
        case union = "union_board_screen"
        case buses = "buses_screen"
        case upExpress = "up_express_screen"
        case networkMap = "network_map_screen"
        case tripDetail = "trip_detail_screen"
        case settings = "settings_screen"
        case paywall = "paywall_screen"
        case onboarding = "onboarding_screen"
        case search = "search_screen"
        case addRoute = "add_route_screen"
    }

    private(set) static var isConfigured = false
    static var hasConsent: Bool {
        // New installs share product analytics by default. A saved false value
        // continues to respect a rider's explicit opt-out.
        UserDefaults.standard.object(forKey: consentKey) as? Bool ?? true
    }

    /// Configures the SDK once during app launch.
    static func configureIfNeeded() {
        guard !isConfigured else { return }

        guard let token = configuredValue(forInfoDictionaryKey: "PostHogProjectToken") else {
            reportMissingConfiguration("POSTHOG_PROJECT_TOKEN")
            return
        }
        guard let host = configuredValue(forInfoDictionaryKey: "PostHogHost") else {
            reportMissingConfiguration("POSTHOG_HOST")
            return
        }

        let config = PostHogConfig(projectToken: token, host: host)
        config.errorTrackingConfig.autoCapture = false
        config.captureApplicationLifecycleEvents = false
        config.captureScreenViews = false
        config.captureElementInteractions = false
        config.captureSwiftUIElementInteractions = false
        config.disableGeoIp = true
        config.sessionReplay = true
        // This flag covers every label, not just inputs. App text and artwork stay readable so replays show
        // which line and step riders are on. Searches, text fields, rider photos, ads and anything that
        // gives away the rider's location are hidden one by one with `.postHogMask()`: any new
        // text field must add it.
        config.sessionReplayConfig.maskAllTextInputs = false
        config.sessionReplayConfig.maskAllImages = false
        config.sessionReplayConfig.maskAllSandboxedViews = true
        // Wireframe mode can't snapshot a UIHostingController root, so every replay was
        // unplayable. Screenshots still mask views marked `.postHogMask()`.
        config.sessionReplayConfig.screenshotMode = true
        // Screenshot mode costs CPU while scrolling, so only half of sessions record.
        // Events are still sent for every session.
        config.sessionReplayConfig.sampleRate = 0.5
        // GOTransitService appends the Metrolinx API key as a `key=` query item on every
        // request URL, and replay's network plugin records the full URL verbatim — so
        // telemetry stays off to avoid leaking that key into PostHog.
        config.sessionReplayConfig.captureNetworkTelemetry = false
        config.logs.serviceName = "go-transit-tracker-ios"
        PostHogSDK.shared.setup(config)
        isConfigured = true

        if !hasConsent {
            PostHogSDK.shared.optOut()
        } else {
            logPostHogExport("PostHog analytics configured")
        }
    }

    private static func configuredValue(forInfoDictionaryKey key: String) -> String? {
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String else {
            return nil
        }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty || trimmed.contains("$(") ? nil : trimmed
    }

    private static func reportMissingConfiguration(_ variable: String) {
        #if DEBUG
        print("[Analytics] PostHog disabled: \(variable) is missing or unresolved in the app Info.plist.")
        #endif
    }

    // MARK: - Replay quiet periods

    /// Screenshot replay captures the screen on the main thread, which froze the app for up to 3 s
    /// while a sheet opened or a search loaded (`docs/perf/trip-detail-hang-2026-11.md`). Busy
    /// moments pause capture and it resumes shortly after the last one ends. Only a recording that
    /// was running is resumed, and sampling and opt-out are re-checked by the SDK on resume.
    private static var replayBusyCount = 0
    private static var replayPausedByBusy = false
    private static var replayResumeTask: Task<Void, Never>?
    private static var replayWatchdogTask: Task<Void, Never>?

    static func beginReplayQuietPeriod() {
        guard isConfigured, hasConsent else { return }
        replayBusyCount += 1
        replayResumeTask?.cancel()
        replayResumeTask = nil
        guard !replayPausedByBusy, PostHogSDK.shared.isSessionReplayActive() else { return }
        PostHogSDK.shared.stopSessionRecording()
        replayPausedByBusy = true
        // A missed end call must never leave replay off for the rest of the session.
        replayWatchdogTask?.cancel()
        replayWatchdogTask = Task {
            try? await Task.sleep(for: .seconds(20))
            guard !Task.isCancelled else { return }
            replayBusyCount = 0
            resumeReplayIfPaused()
        }
    }

    static func endReplayQuietPeriod() {
        guard replayBusyCount > 0 else { return }
        replayBusyCount -= 1
        guard replayBusyCount == 0, replayPausedByBusy else { return }
        replayResumeTask?.cancel()
        // Lets the sheet's staged sections and the result rows settle before capture restarts.
        replayResumeTask = Task {
            try? await Task.sleep(for: .milliseconds(1200))
            guard !Task.isCancelled, replayBusyCount == 0 else { return }
            resumeReplayIfPaused()
        }
    }

    private static func resumeReplayIfPaused() {
        replayWatchdogTask?.cancel()
        replayWatchdogTask = nil
        guard replayPausedByBusy else { return }
        replayPausedByBusy = false
        guard isConfigured, hasConsent else { return }
        PostHogSDK.shared.startSessionRecording(resumeCurrent: true)
    }

    static func setConsent(_ enabled: Bool) {
        UserDefaults.standard.set(enabled, forKey: consentKey)
        guard isConfigured else { return }
        if enabled {
            PostHogSDK.shared.optIn()
        } else {
            PostHogSDK.shared.optOut()
        }
    }

    /// Sends only purpose-written app logs through the dedicated PostHog logger.
    private static func logPostHogExport(_ message: String) {
        guard isConfigured, hasConsent else { return }
        PostHogSDK.shared.captureLog(
            message,
            level: .info,
            attributes: ["logger.name": "go_transit_tracker.posthog_export"]
        )
    }

    static func logScreenView(_ screen: Screen) {
        #if DEBUG
        print("[Analytics] ScreenView: \(screen.rawValue)")
        #endif

        guard isConfigured, hasConsent else { return }
        PostHogSDK.shared.screen(screen.rawValue)
    }

    enum Event {
        case paywallView(source: String)
        case paywallPlanSelected(plan: String)
        case paywallPurchaseSuccess(plan: String)
        case paywallPurchaseCancelled
        case freePreviewGrantApplied(grantID: String, days: Int)
        case freePreviewGiftSheetDismissed(grantID: String)
        case onboardingCompleted(method: String)
        case onboardingFavouritesSkipped
        case searchDirectOnlyToggled(enabled: Bool)
        case favoriteRouteToggled(saved: Bool)
        case favoriteRouteOpened
        /// A complete From/To pair on Buses. Never says which stops.
        case busPairChosen
        /// Nearby buses were shown. Never says where.
        case busNearbyShown
        /// A place from Apple Maps was chosen in Search. Never says which.
        case searchPlaceChosen
        case dataIssueReportQueued
        case featureRequestSubmitted
        case featureRequestVoteChanged(action: String)
        case tripDetailOpened(source: TripDetailSource, line: String?)
        case tripSaved(source: String, line: String?)
        case lineFilterChanged(screen: Screen, line: String?)
        case onboardingStepViewed(step: String)
        case searchStarted
        case searchStepReached(step: String)
        case searchResultsShown
        case searchNoResults(reason: String)
        case searchResultTapped
        case searchAbandoned(step: String)
        case tripRemoved(source: String)
        case tripTrackingStarted
        case tripTrackingPaused
        case tripReminderCreated
        case tripReminderCancelled
        case wrappedOpened(year: Int, rideCount: Int)
        case wrappedPeriodChanged(year: Int, period: String)
        case wrappedShareTapped(period: String)
        case wrappedTripTapped(rank: Int)
        case reviewPromptRequested(trigger: String, appVersion: String?)
        case reviewLinkTapped(source: String)
    }

    /// Where a trip detail was opened from (`trip_detail_opened.source`).
    enum TripDetailSource: String {
        case routes
        case addRoute = "add_route"
        case union
        case upExpress = "up_express"
        case buses
        case myTrips = "my_trips"
        case myTripsPast = "my_trips_past"
        case history
        case stationSheet = "station_sheet"
        case addedToast = "added_toast"
        case notification
        case alternateTrip = "alternate_trip"
    }

    /// Line or bus route code only ("LW", "40A"). Anything longer is dropped, so a
    /// station, trip or itinerary label can't slip into analytics.
    static func lineProperty(_ code: String?) -> String? {
        let normalized = GOLine.normalizedCode(code)
        guard (1...4).contains(normalized.count),
              normalized.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) else { return nil }
        return normalized
    }

    static func logEvent(_ event: Event) {
        let name: String
        let logMessage: String?
        var properties: [String: Any] = [:]

        switch event {
        case .paywallView(let source):
            name = "paywall_impression"
            properties["source"] = source
            logMessage = nil
        case .paywallPlanSelected(let plan):
            name = "paywall_plan_selected"
            properties["plan"] = plan
            logMessage = nil
        case .paywallPurchaseSuccess(let plan):
            name = "purchase_success"
            properties["plan"] = plan
            logMessage = nil
        case .paywallPurchaseCancelled:
            name = "purchase_cancelled"
            logMessage = nil
        case .freePreviewGrantApplied(let grantID, let days):
            name = "free_preview_grant_applied"
            properties["grant_id"] = grantID
            properties["days"] = days
            logMessage = nil
        case .freePreviewGiftSheetDismissed(let grantID):
            name = "free_preview_gift_sheet_dismissed"
            properties["grant_id"] = grantID
            logMessage = nil
        case .onboardingCompleted(let method):
            name = "onboarding_completed"
            properties["method"] = method
            logMessage = "Onboarding completed"
        case .onboardingFavouritesSkipped:
            name = "onboarding_favourites_skipped"
            logMessage = nil
        case .searchDirectOnlyToggled(let enabled):
            name = "search_direct_only_toggled"
            properties["enabled"] = enabled
            logMessage = nil
        case .favoriteRouteToggled(let saved):
            name = "favorite_route_toggled"
            properties["saved"] = saved
            logMessage = nil
        case .favoriteRouteOpened:
            name = "favorite_route_opened"
            logMessage = nil
        case .busPairChosen:
            name = "bus_pair_chosen"
            logMessage = nil
        case .busNearbyShown:
            name = "bus_nearby_shown"
            logMessage = nil
        case .searchPlaceChosen:
            name = "search_place_chosen"
            logMessage = nil
        case .dataIssueReportQueued:
            name = "data_issue_report_queued"
            logMessage = "Data issue report queued offline"
        case .featureRequestSubmitted:
            name = "feature_request_submitted"
            logMessage = "Feature request submitted"
        case .featureRequestVoteChanged(let action):
            name = "feature_request_vote_changed"
            properties["action"] = action
            logMessage = nil
        case .tripDetailOpened(let source, let line):
            name = "trip_detail_opened"
            properties["source"] = source.rawValue
            properties["line"] = lineProperty(line)
            logMessage = nil
        case .tripSaved(let source, let line):
            name = "trip_saved"
            properties["source"] = source
            properties["line"] = lineProperty(line)
            logMessage = nil
        case .lineFilterChanged(let screen, let line):
            name = "line_filter_changed"
            properties["screen"] = screen.rawValue
            properties["line"] = line == nil ? "all" : lineProperty(line)
            logMessage = nil
        case .onboardingStepViewed(let step):
            name = "onboarding_step_viewed"
            properties["step"] = step
            logMessage = nil
        case .searchStarted:
            name = "search_started"
            logMessage = nil
        case .searchStepReached(let step):
            name = "search_step_reached"
            properties["step"] = step
            logMessage = nil
        case .searchResultsShown:
            name = "search_results_shown"
            logMessage = nil
        case .searchNoResults(let reason):
            name = "search_no_results"
            properties["reason"] = reason
            logMessage = nil
        case .searchResultTapped:
            name = "search_result_tapped"
            logMessage = nil
        case .searchAbandoned(let step):
            name = "search_abandoned"
            properties["step"] = step
            logMessage = nil
        case .tripRemoved(let source):
            name = "trip_removed"
            properties["source"] = source
            logMessage = nil
        case .tripTrackingStarted:
            name = "trip_tracking_started"
            logMessage = "Live trip tracking started"
        case .tripTrackingPaused:
            name = "trip_tracking_paused"
            logMessage = nil
        case .tripReminderCreated:
            name = "trip_reminder_created"
            logMessage = nil
        case .tripReminderCancelled:
            name = "trip_reminder_cancelled"
            logMessage = nil
        case .wrappedOpened(let year, let rideCount):
            name = "wrapped_opened"
            properties["year"] = year
            properties["ride_count"] = rideCount
            logMessage = nil
        case .wrappedPeriodChanged(let year, let period):
            name = "wrapped_period_changed"
            properties["year"] = year
            properties["period"] = period
            logMessage = nil
        case .wrappedShareTapped(let period):
            name = "wrapped_share_tapped"
            properties["period"] = period
            logMessage = nil
        case .wrappedTripTapped(let rank):
            name = "wrapped_trip_tapped"
            properties["rank"] = rank
            logMessage = nil
        case .reviewPromptRequested(let trigger, let appVersion):
            name = "review_prompt_requested"
            properties["trigger"] = trigger
            if let appVersion { properties["app_version"] = appVersion }
            logMessage = nil
        case .reviewLinkTapped(let source):
            name = "review_link_tapped"
            properties["source"] = source
            logMessage = nil
        }

        #if DEBUG
        print("[Analytics] Event: \(name)")
        #endif

        guard isConfigured, hasConsent else { return }
        if let logMessage {
            logPostHogExport(logMessage)
        }
        PostHogSDK.shared.capture(name, properties: properties.isEmpty ? nil : properties)
    }
}
