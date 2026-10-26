//
//  MyTrainsHistoryView.swift
//  Go Transit-Tracker
//
//  History of all completed trips the rider has ever saved to My Trips.
//  Opens as a sheet from the My Trips header. Sorted by date (newest first),
//  deduplicated by stable trip ID.
//

import SwiftUI

struct MyTrainsHistoryView: View {
    @EnvironmentObject private var navigation: AppShellNavigationModel
    @EnvironmentObject private var settings: AppSettings
    @ObservedObject private var historyStore = TransitHistoryStore.shared
    @Environment(\.dismiss) private var dismiss

    /// Deduplicated, sorted newest-first.
    private var trips: [CompletedTrackedTrip] {
        var seen = Set<String>()
        return historyStore.completedTrips
            .filter { seen.insert($0.id).inserted }
            .sorted { $0.departureDate > $1.departureDate }
    }

    /// Group trips by month/year for section headers.
    private var groupedTrips: [(key: String, trips: [CompletedTrackedTrip])] {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMMM yyyy"
        let grouped = Dictionary(grouping: trips) { formatter.string(from: $0.departureDate) }
        return grouped
            .map { (key: $0.key, trips: $0.value) }
            .sorted { ($0.trips.first?.departureDate ?? .distantPast) > ($1.trips.first?.departureDate ?? .distantPast) }
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 0) {
                // Explicit title — the system large navigation title did not render
                // reliably inside this sheet-hosted NavigationStack, so the header
                // appeared to be missing.
                Text("Trip History")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(ShellTheme.primaryText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, ShellTheme.horizontalPadding)
                    .padding(.top, 4)
                    .padding(.bottom, 8)

                Group {
                    if trips.isEmpty {
                        emptyState
                    } else {
                        tripList
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .background(ShellTheme.sheetBackground)
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(ShellTheme.sheetBackground, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") { dismiss() }
                        .fontWeight(.semibold)
                        .foregroundStyle(ShellTheme.accent)
                }
            }
        }
        .fontDesign(.rounded)
        .appPreferredColorScheme()
        .presentationBackground(ShellTheme.sheetBackground)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Spacer()
            Image(systemName: "clock.arrow.trianglehead.counterclockwise.rotate.90")
                .font(.system(size: 40))
                .foregroundStyle(ShellTheme.tertiaryText)
            Text("No trips yet")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(ShellTheme.secondaryText)
            Text("Completed trips from My Trips will appear here.")
                .font(.system(size: 14))
                .foregroundStyle(ShellTheme.tertiaryText)
                .multilineTextAlignment(.center)
            Spacer()
        }
        .padding(.horizontal, ShellTheme.horizontalPadding)
    }

    private var tripList: some View {
        List {
            ForEach(groupedTrips, id: \.key) { section in
                Section {
                    ForEach(section.trips) { trip in
                        HistoryTripRow(trip: trip, settings: settings) {
                            openDetail(for: trip)
                        }
                        .shellScheduleListRowChrome()
                    }
                } header: {
                    Text(section.key.uppercased())
                        .font(.system(size: 12, weight: .semibold))
                        .tracking(ShellTheme.sectionLabelTracking)
                        .foregroundStyle(ShellTheme.tertiaryText)
                        .textCase(nil)
                }
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
        .scrollIndicators(.hidden)
    }

    private func openDetail(for trip: CompletedTrackedTrip) {
        // Use the catalog/transient-aware resolver so bus stops (numeric codes that
        // don't map to a rail station) still open — the rail-only lookup silently
        // failed for saved bus trips, so tapping them did nothing.
        guard let from = ShellTripFactory.station(for: trip.fromCode, name: trip.fromName ?? trip.fromCode),
              let to = ShellTripFactory.station(for: trip.toCode, name: trip.toName ?? trip.toCode) else { return }

        let minutes = max(1, Int(round(trip.rideDuration / 60)))
        // Reopen with the real last-known snapshot (platform, delay status, mode) that
        // was captured when this trip was marked completed — not blank placeholders.
        // `tripNumber` stays nil on purpose: history entries are static records and
        // `ShellTripDetailView.isHistoryTrip` uses an empty trip number to suppress
        // live alert/network fetches for a trip that may be months old.
        let goTrip = GoViewModel.GoTrip(
            tripNumber: nil,
            lineCode: trip.lineCode,
            lineName: trip.lineName,
            departDate: trip.departureDate,
            arrivalDate: trip.arrivalDate,
            duration: AppTheme.durationLabel(minutes: minutes),
            platform: trip.platformText,
            likelyPlatform: nil,
            likelyPlatformConfidence: nil,
            likelyPlatformSampleSize: nil,
            status: .departed,
            statusDetail: trip.statusDetail,
            mode: trip.mode == "bus" ? .bus : .train,
            timelineStops: nil,
            isExpress: trip.isExpress
        )
        let selection = TripDetailSelection(id: trip.id, trip: goTrip, from: from, to: to)
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
            navigation.presentTripDetail(selection, source: .history)
        }
    }
}

// MARK: - History Trip Row

private struct HistoryTripRow: View {
    let trip: CompletedTrackedTrip
    let settings: AppSettings
    let onTap: () -> Void

    private var line: GOLine? { GOLine.find(code: trip.lineCode) }
    private var lineColor: Color { line?.displayColor ?? Color("TransitGreen") }

    private var dateText: String {
        let formatter = DateFormatter()
        formatter.dateFormat = settings.timeFormat == .twentyFourHour ? "MMM d" : "MMM d"
        return formatter.string(from: trip.departureDate)
    }

    private var timeText: String {
        let formatter = DateFormatter()
        formatter.dateFormat = settings.timeFormat == .twentyFourHour ? "HH:mm" : "h:mm a"
        let depart = formatter.string(from: trip.departureDate)
        let arrive = formatter.string(from: trip.arrivalDate)
        return "\(depart) → \(arrive)"
    }

    private var durationText: String {
        let minutes = max(1, Int(round(trip.rideDuration / 60)))
        return AppTheme.durationLabel(minutes: minutes)
    }

    private var routeTitle: String {
        trip.routeLabel
            .replacingOccurrences(of: " → ", with: " – ")
            .replacingOccurrences(of: "→", with: "–")
    }

    var body: some View {
        Button(action: onTap) {
            HStack(alignment: .center, spacing: 12) {
                GOLineBadge(lineCode: trip.lineCode, logoHeight: 12, fontSize: 12)
                    .frame(width: 48, alignment: .center)

                VStack(alignment: .leading, spacing: 3) {
                    Text(routeTitle)
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(ShellTheme.primaryText)
                        .lineLimit(1)

                    HStack(spacing: 6) {
                        Text(timeText)
                            .font(.system(size: 13))
                            .foregroundStyle(ShellTheme.secondaryText)
                        Text("·")
                            .foregroundStyle(ShellTheme.tertiaryText)
                        Text(durationText)
                            .font(.system(size: 13))
                            .foregroundStyle(ShellTheme.tertiaryText)
                    }
                }

                Spacer(minLength: 0)

                Text(dateText)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(ShellTheme.tertiaryText)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(routeTitle), \(dateText), \(timeText)")
    }
}
