import SwiftUI

/// This trip's tracking state. The sheet used to observe the app-wide tracking
/// and reminder managers, so any update for any trip re-ran the whole sheet.
struct TripTrackingState: Equatable {
    var isSaved = false
    var hasLiveActivity = false
    var reminderFireDate: Date?

    static func current(trip: GoViewModel.GoTrip, from: GOStation, to: GOStation) -> TripTrackingState {
        let tracker = TrainTrackingManager.shared
        return TripTrackingState(
            isSaved: tracker.isSaved(trip: trip, from: from, to: to),
            hasLiveActivity: tracker.hasLiveActivity(trip: trip, from: from, to: to),
            reminderFireDate: ReminderManager.shared.pendingReminders.first { $0.payload.id == trip.id }?.fireDate
        )
    }
}

/// Watches the managers and reports only when this trip's state changes.
struct TripTrackingObserver: View {
    let trip: GoViewModel.GoTrip
    let from: GOStation
    let to: GOStation
    let onChange: (TripTrackingState) -> Void
    @ObservedObject private var tracker = TrainTrackingManager.shared
    @ObservedObject private var reminderManager = ReminderManager.shared

    var body: some View {
        let state = TripTrackingState(
            isSaved: tracker.isSaved(trip: trip, from: from, to: to),
            hasLiveActivity: tracker.hasLiveActivity(trip: trip, from: from, to: to),
            reminderFireDate: reminderManager.pendingReminders.first { $0.payload.id == trip.id }?.fireDate
        )
        Color.clear
            .accessibilityHidden(true)
            .onChange(of: state, initial: true) { _, new in onChange(new) }
    }
}
