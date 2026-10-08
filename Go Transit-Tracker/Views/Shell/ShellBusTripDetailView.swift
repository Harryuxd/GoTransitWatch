import SwiftUI

struct ShellBusTripDetailView: View {
    let trip: GoViewModel.GoTrip
    let from: GOStation
    let to: GOStation

    var body: some View {
        ShellTripDetailView(trip: trip, from: from, to: to)
    }
}
