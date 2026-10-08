import Foundation
import FirebaseCore
#if canImport(FirebaseAnalytics)
import FirebaseAnalytics
#endif

//
//  AppAnalytics.swift
//  Go Transit-Tracker
//
//  Centralized event and screen telemetry dispatcher for GO transit watch.
//  Dispatches to Firebase Analytics when available and prints diagnostics in DEBUG.
//

enum AppAnalytics {

    // MARK: - Screen Views

    enum Screen: String {
        case routes = "routes_screen"
        case departures = "departures_screen"
        case myTrains = "my_trains_screen"
        case union = "union_board_screen"
        case upExpress = "up_express_screen"
        case networkMap = "network_map_screen"
        case tripDetail = "trip_detail_screen"
        case settings = "settings_screen"
        case paywall = "paywall_screen"
        case onboarding = "onboarding_screen"
    }

    static func logScreenView(_ screen: Screen, class: String? = nil) {
        #if DEBUG
        print("[Analytics] ScreenView: \(screen.rawValue)")
        #endif

        #if canImport(FirebaseAnalytics)
        Analytics.logEvent(AnalyticsEventScreenView, parameters: [
            AnalyticsParameterScreenName: screen.rawValue,
            AnalyticsParameterScreenClass: `class` ?? screen.rawValue
        ])
        #endif
    }

    // MARK: - Key Engagement Events

    enum Event {
        case paywallView(source: String)
        case paywallPlanSelected(plan: String)
        case paywallPurchaseSuccess(plan: String)
        case paywallPurchaseCancelled
        case promoCodeRedeemed(code: String, durationDays: Int)
        case liveActivityStarted(tripId: String)
        case trainAddedToFavorites(line: String)
        case trainRemovedFromFavorites(line: String)
        case platformGateTapped(station: String)
        case serviceAlertViewed(alertCount: Int)
    }

    static func logEvent(_ event: Event) {
        let name: String
        var parameters: [String: Any] = [:]

        switch event {
        case .paywallView(let source):
            name = "paywall_impression"
            parameters["source"] = source
        case .paywallPlanSelected(let plan):
            name = "paywall_plan_selected"
            parameters["plan"] = plan
        case .paywallPurchaseSuccess(let plan):
            name = "purchase_success"
            parameters["plan"] = plan
        case .paywallPurchaseCancelled:
            name = "purchase_cancelled"
        case .promoCodeRedeemed(let code, let durationDays):
            name = "promo_code_redeemed"
            parameters["code"] = code
            parameters["duration_days"] = durationDays
        case .liveActivityStarted(let tripId):
            name = "live_activity_started"
            parameters["trip_id"] = tripId
        case .trainAddedToFavorites(let line):
            name = "favorite_train_added"
            parameters["line"] = line
        case .trainRemovedFromFavorites(let line):
            name = "favorite_train_removed"
            parameters["line"] = line
        case .platformGateTapped(let station):
            name = "platform_gate_tapped"
            parameters["station"] = station
        case .serviceAlertViewed(let count):
            name = "service_alerts_viewed"
            parameters["count"] = count
        }

        #if DEBUG
        print("[Analytics] Event: \(name) with params: \(parameters)")
        #endif

        #if canImport(FirebaseAnalytics)
        Analytics.logEvent(name, parameters: parameters)
        #endif
    }
}
