//
//  AppShellNavigation.swift
//  Go Transit-Tracker
//
//  Five-tab Flighty-style shell: Trips, Union, UP, Map, Settings.
//  Service alerts live under Settings rather than a root tab.
//

import SwiftUI
import Combine

enum AppSection: Int, CaseIterable, Hashable, Identifiable {
    case trips
    case union
    case up
    case map
    case settings

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .trips:    return "Trips"
        case .union:    return "Union"
        case .up:       return "UP"
        case .map:      return "Map"
        case .settings: return "Settings"
        }
    }

    var systemImage: String {
        switch self {
        case .trips:    return "tram.fill"
        case .union:    return "building.2.fill"
        case .up:       return "airplane.departure"
        case .map:      return "map"
        case .settings: return "gearshape"
        }
    }
}

@MainActor
final class AppShellNavigationModel: ObservableObject {
    @Published var selectedSection: AppSection? = .trips
    /// When set, Trips opens Trip Detail for this Live Activity / deep-link trip.
    @Published var pendingTripDeepLink: PendingTripDeepLink?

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

    func openTrip(_ pending: PendingTripDeepLink, settings: AppSettings) {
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
        settings.lastFromStopCode = from
        settings.lastToStopCode = to
        pendingTripDeepLink = normalized

        NotificationCenter.default.post(
            name: SharedDefaults.widgetRouteRequestedNotification,
            object: nil,
            userInfo: [
                "fromCode": from,
                "toCode": to,
            ]
        )
    }

    func consumePendingTripDeepLink() -> PendingTripDeepLink? {
        let value = pendingTripDeepLink
        pendingTripDeepLink = nil
        return value
    }

    func focusSchedule() {
        selectedSection = .trips
    }

    func focusUnion() {
        selectedSection = .union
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
