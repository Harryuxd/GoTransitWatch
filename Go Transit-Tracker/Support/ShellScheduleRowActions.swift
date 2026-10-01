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
        if let legs = trip.journeyLegs {
            BusJourneyLegStore.shared.store(legs, forID: payload.id)
        }

        if tracker.isSaved(trip: trip, from: from, to: to) {
            Task {
                if entitlementManager.hasAccess(to: .tracking),
                   !tracker.isTracking(tripID: payload.id),
                   NetworkMonitor.shared.isConnected {
                    await tracker.track(payload, entitlementManager: entitlementManager)
                }
                guard let selection = ShellTripFactory.selection(from: payload) else { return }
                navigation.notifyAddedToMyTrains(selection: selection)
                navigation.presentTripDetail(selection)
            }
            return
        }

        guard NetworkMonitor.shared.isConnected else {
            ShellHaptics.error()
            navigation.notifyOfflineActionBlocked(message: "Cannot track trains while offline")
            return
        }

        Task {
            await tracker.saveToMyTrains(payload, entitlementManager: entitlementManager)
            ShellHaptics.trainAdded()
            settings.recordRecentRouteKey("\(from.stopCode)|\(to.stopCode)")
            if let selection = ShellTripFactory.selection(from: payload) {
                navigation.notifyAddedToMyTrains(selection: selection)
            } else {
                navigation.selectedSection = .myTrains
                navigation.leavePlanTabs()
                navigation.prefersMediumHomeSheet = true
            }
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
        let tracker = TrainTrackingManager.shared
        guard !tracker.isSaved(trip: trip, from: from, to: to) else { return }

        guard NetworkMonitor.shared.isConnected else {
            ShellHaptics.error()
            navigation.notifyOfflineActionBlocked(message: "Cannot track trains while offline")
            return
        }

        ShellHaptics.lightImpact()
        let payload = TripPayloadFactory.makePayload(
            trip: trip,
            from: from,
            to: to,
            hasPlatformAccess: entitlementManager.hasAccess(to: .platformNumbers)
        )
        if let legs = trip.journeyLegs {
            BusJourneyLegStore.shared.store(legs, forID: payload.id)
        }
        Task {
            await TrainTrackingManager.shared.saveToMyTrains(
                payload,
                entitlementManager: entitlementManager
            )
            ShellHaptics.trainAdded()
            settings.recordRecentRouteKey("\(from.stopCode)|\(to.stopCode)")
            if let selection = ShellTripFactory.selection(from: payload) {
                navigation.notifyAddedToMyTrains(selection: selection)
            } else {
                navigation.selectedSection = .myTrains
                navigation.leavePlanTabs()
                navigation.prefersMediumHomeSheet = true
            }
        }
    }
}
