import SwiftUI
import Combine

/// Route list that opens straight into the first route, so the next train is on screen at launch
/// (one tap or less, per the watchOS guidelines). The back button returns to the route list.
struct RootView: View {
    @StateObject private var store = WatchRoutesStore()
    @ObservedObject private var session = WatchSessionStore.shared
    @State private var path: [WatchRoute] = []
    @State private var didAutoOpen = false

    private var upcomingTrips: [TripReminderPayload] {
        let now = Date()
        return (session.payload?.savedTrips ?? [])
            .filter { $0.arrivalDate > now }
            .sorted { $0.departureDate < $1.departureDate }
    }

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if !upcomingTrips.isEmpty {
                    Section("My Trips") {
                        ForEach(upcomingTrips) { trip in
                            NavigationLink {
                                TripDetailView(
                                    item: trip.asDepartureItem,
                                    route: WatchRoute(fromCode: trip.fromCode, toCode: trip.toCode),
                                    timeFormat: timeFormat
                                )
                            } label: {
                                SavedTripRow(trip: trip, timeFormat: timeFormat)
                            }
                        }
                    }
                }
                Section("Routes") {
                    ForEach(store.routes) { route in
                        NavigationLink(value: route) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(route.fromName)
                                    .font(.headline)
                                Label(route.toName, systemImage: "arrow.right")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                            .lineLimit(2)
                        }
                        .accessibilityLabel("\(route.fromName) to \(route.toName)")
                    }
                }
                if session.payload == nil {
                    Label("Open GO on iPhone to sync your routes", systemImage: "iphone")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .listRowBackground(Color.clear)
                }
            }
            .navigationTitle("GO")
            .navigationDestination(for: WatchRoute.self) { route in
                DeparturesView(route: route)
            }
        }
        .tint(WatchTheme.accent)
        .onAppear {
            if let payload = session.payload { store.apply(payload) }
            guard !didAutoOpen, let first = store.routes.first else { return }
            didAutoOpen = true
            path = [first]
        }
        .onReceive(session.$payload.compactMap { $0 }) { store.apply($0) }
    }

    private var timeFormat: AppSettings.TimeFormat {
        AppSettings.TimeFormat(rawValue: session.payload?.timeFormatRaw ?? "") ?? .twelveHour
    }
}

private struct SavedTripRow: View {
    let trip: TripReminderPayload
    let timeFormat: AppSettings.TimeFormat

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(trip.departureDate.formattedTransitTime(using: timeFormat))
                    .font(.title3.weight(.semibold))
                Spacer(minLength: 4)
                WatchLineChip(code: trip.lineCode)
            }
            Text("\(trip.fromCode) → \(trip.toCode)")
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "\(trip.fromName) to \(trip.toName), departs \(trip.departureDate.formattedTransitTime(using: timeFormat))"
        )
    }
}
