//
//  ShellScheduleRowActions.swift
//  Shared tap-to-add / open-detail behavior for Routes and Union rows.
//

import SwiftUI

enum ShellScheduleRowActions {
    @MainActor
    static func handleRowTap(
        trip: GoViewModel.GoTrip,
        from: GOStation,
        to: GOStation,
        navigation: AppShellNavigationModel,
        entitlementManager: EntitlementManager,
        settings: AppSettings
    ) {
        ShellHaptics.lightImpact()
        let tracker = TrainTrackingManager.shared
        let payload = TripPayloadFactory.makePayload(
            trip: trip,
            from: from,
            to: to,
            hasPlatformAccess: entitlementManager.hasAccess(to: .platformNumbers)
        )

        if tracker.isSaved(tripID: trip.id) {
            if entitlementManager.hasAccess(to: .tracking),
               !tracker.isTracking(tripID: trip.id) {
                Task { await tracker.track(payload) }
            }
            guard let selection = ShellTripFactory.selection(from: payload) else { return }
            navigation.presentTripDetail(selection)
            return
        }

        Task { await tracker.saveToMyTrains(payload) }
        settings.recordRecentRouteKey("\(from.stopCode)|\(to.stopCode)")
        if let selection = ShellTripFactory.selection(from: payload) {
            navigation.notifyAddedToMyTrains(selection: selection)
        } else {
            navigation.selectedSection = .myTrains
            navigation.isPresentingSearchTab = false
            navigation.prefersMediumHomeSheet = true
        }
    }

    @MainActor
    static func addFromSwipe(
        trip: GoViewModel.GoTrip,
        from: GOStation,
        to: GOStation,
        navigation: AppShellNavigationModel,
        entitlementManager: EntitlementManager,
        settings: AppSettings
    ) {
        ShellHaptics.lightImpact()
        let payload = TripPayloadFactory.makePayload(
            trip: trip,
            from: from,
            to: to,
            hasPlatformAccess: entitlementManager.hasAccess(to: .platformNumbers)
        )
        Task { await TrainTrackingManager.shared.saveToMyTrains(payload) }
        settings.recordRecentRouteKey("\(from.stopCode)|\(to.stopCode)")
        if let selection = ShellTripFactory.selection(from: payload) {
            navigation.notifyAddedToMyTrains(selection: selection)
        }
    }
}
