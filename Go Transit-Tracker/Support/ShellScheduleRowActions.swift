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
        guard ScheduleResumePolicy.canSave(departure: trip.departDate, arrival: trip.arrivalDate) else {
            navigation.expiredTripNotice = true
            return
        }
        ShellHaptics.lightImpact()
        let tracker = TrainTrackingManager.shared
        let payload = TripPayloadFactory.makePayload(
            trip: trip,
            from: from,
            to: to,
            hasPlatformAccess: entitlementManager.hasAccess(to: .platformNumbers)
        )

        if tracker.isSaved(trip: trip, from: from, to: to) {
            Task {
                guard let selection = ShellTripFactory.selection(from: payload) else { return }
                navigation.notifyAddedToMyTrains(selection: selection)
                navigation.presentTripDetail(selection)
            }
            return
        }

        // Adding a new trip to My Trips is a Pro feature.
        guard entitlementManager.hasAccess(to: .savedTrips) else {
            entitlementManager.presentPaywall(source: .savedTrips, bypassSessionLimit: true)
            return
        }

        Task {
            await tracker.saveToMyTrains(payload, entitlementManager: entitlementManager)
            guard tracker.isSaved(tripID: payload.id) else {
                navigation.expiredTripNotice = true
                return
            }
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
        guard ScheduleResumePolicy.canSave(departure: trip.departDate, arrival: trip.arrivalDate) else {
            navigation.expiredTripNotice = true
            return
        }
        let tracker = TrainTrackingManager.shared
        guard !tracker.isSaved(trip: trip, from: from, to: to) else { return }

        // Adding a new trip to My Trips is a Pro feature.
        guard entitlementManager.hasAccess(to: .savedTrips) else {
            entitlementManager.presentPaywall(source: .savedTrips, bypassSessionLimit: true)
            return
        }

        ShellHaptics.lightImpact()
        let payload = TripPayloadFactory.makePayload(
            trip: trip,
            from: from,
            to: to,
            hasPlatformAccess: entitlementManager.hasAccess(to: .platformNumbers)
        )
        Task {
            await TrainTrackingManager.shared.saveToMyTrains(
                payload,
                entitlementManager: entitlementManager
            )
            guard tracker.isSaved(tripID: payload.id) else {
                navigation.expiredTripNotice = true
                return
            }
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
