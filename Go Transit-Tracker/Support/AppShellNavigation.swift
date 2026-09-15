//
//  AppShellNavigation.swift
//  Go Transit-Tracker
//
//  Root shell sections: My Trains, Trips, Tracking, Map, Settings.
//  Union live board is not a tab — Trips hub opens it as a sheet via focusUnion().
//

import SwiftUI
import Combine

enum AppSection: Int, CaseIterable, Hashable, Identifiable {
    case myTrains
    case trips
    case tracked
    case map
    case settings

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .myTrains: return "My Trains"
        case .trips:    return "Trips"
        case .tracked:  return "Tracking"
        case .map:      return "Map"
        case .settings: return "Settings"
        }
    }

    var systemImage: String {
        switch self {
        case .myTrains: return "train.side.front.car"
        case .trips:    return "tram.fill"
        case .tracked:  return "star.fill"
        case .map:      return "map"
        case .settings: return "gearshape"
        }
    }

    /// Tabs shown in the bar / iPad sidebar.
    static var visibleSections: [AppSection] {
        allCases
    }
}

@MainActor
final class AppShellNavigationModel: ObservableObject {
    @Published var selectedSection: AppSection? = .myTrains
    /// When set, Trips opens Trip Detail for this Live Activity / deep-link trip.
    @Published var pendingTripDeepLink: PendingTripDeepLink?
    /// Union board presented as a sheet (no longer a root tab).
    @Published var isPresentingUnionBoard = false

    func openRoute(fromCode: String, toCode: String, settings: AppSettings) {
        let from = GOStation.canonicalStopCode(for: fromCode) ?? fromCode.uppercased()
        let to = GOStation.canonicalStopCode(for: toCode) ?? toCode.uppercased()
        selectedSection = .trips
        settings.lastFromStopCode = from
        settings.lastToStopCode = to

        NotificationCenter.default.post(
            name: SharedDefaults.widgetRouteRequestedNotification,
            object: nil,
            userInfo: [
                "fromCode": from,
                "toCode": to,
            ]
        )
    }

    func openTrip(_ pending: PendingTripDeepLink) {
        let from = GOStation.canonicalStopCode(for: pending.fromCode) ?? pending.fromCode.uppercased()
        let to = GOStation.canonicalStopCode(for: pending.toCode) ?? pending.toCode.uppercased()
        let normalized = PendingTripDeepLink(
            fromCode: from,
            toCode: to,
            tripNumber: pending.tripNumber,
            departDate: pending.departDate,
            arrivalDate: pending.arrivalDate,
            lineCode: pending.lineCode,
            lineName: pending.lineName,
            platformText: pending.platformText
        )
        selectedSection = .trips
        // Trip detail resolves from/to from the pending payload — do not rewrite the Trips home route.
        pendingTripDeepLink = normalized
    }

    func consumePendingTripDeepLink() -> PendingTripDeepLink? {
        let value = pendingTripDeepLink
        pendingTripDeepLink = nil
        return value
    }

    func focusSchedule() {
        selectedSection = .trips
    }

    func focusMyTrains() {
        selectedSection = .myTrains
    }

    /// Opens the Union live board sheet (reachable from the Trips hub card).
    func focusUnion() {
        isPresentingUnionBoard = true
    }

    /// Switches to the Tracked tab (reachable from the Trips hub tracking card).
    func focusTracked() {
        selectedSection = .tracked
    }
}

func isPadRegularLayout(_ horizontalSizeClass: UserInterfaceSizeClass?) -> Bool {
    UIDevice.current.userInterfaceIdiom == .pad && horizontalSizeClass == .regular
}

func activeBinding(_ binding: Binding<Bool>, when isActive: Bool) -> Binding<Bool> {
    Binding(
        get: { isActive && binding.wrappedValue },
        set: { newValue in
            if isActive {
                binding.wrappedValue = newValue
            }
        }
    )
}

enum IPadPolish {
    static let railWidth: CGFloat = 372
    static let panelSpacing: CGFloat = 28
    static let cardSpacing: CGFloat = 22
    static let cardPadding: CGFloat = 22
    static let cardCornerRadius: CGFloat = 28
    static let quietCardCornerRadius: CGFloat = 24
    static let sidePanelWidth: CGFloat = 360
    static let sectionSpacing: CGFloat = 14
    static let shadowColor = Color.black.opacity(0.18)
    static let shadowRadius: CGFloat = 18
    static let shadowYOffset: CGFloat = 6
}
