//
//  TrackedTripsView.swift
//  Go Transit-Tracker
//
//  Permanent Tracked tab: starred trains stay here until the user untracks
//  them (star on GoTripCard). Uses the same expandable GoTripCard as Union
//  and UP; completed (past arrival) cards are dimmed so they read as finished.
//

import SwiftUI
import Combine

struct TrackedTripsView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @ObservedObject private var tracker = TrainTrackingManager.shared
    @State private var detailSelection: TripDetailSelection?
    @State private var now = Date()

    private var isPadLayout: Bool {
        isPadRegularLayout(horizontalSizeClass)
    }

    var body: some View {
        NavigationStack {
            Group {
                if !entitlementManager.hasAccess(to: .tracking) {
                    proLockedState
                } else if tracker.savedTrips.isEmpty {
                    emptyState
                } else {
                    trackedList
                }
            }
            .background(Color.ink.ignoresSafeArea())
            .navigationTitle(isPadLayout ? "Tracked" : "")
            .navigationBarTitleDisplayMode(.inline)
            .toolbarBackground(Color.ink, for: .navigationBar)
            .navigationDestination(item: $detailSelection) { selection in
                TripDetailView(trip: selection.trip, from: selection.from, to: selection.to)
            }
        }
        .onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) { value in
            now = value
        }
    }

    private var emptyState: some View {
        VStack(spacing: 16) {
            Image(systemName: "star")
                .font(.system(size: 42, weight: .light))
                .foregroundStyle(Color.lime.opacity(0.85))
            Text("No tracked trains")
                .font(.headline)
                .foregroundStyle(Color.paper.opacity(0.85))
            Text("Tap the star on a trip to save it here. It stays until you untrack it.")
                .font(.subheadline)
                .foregroundStyle(Color.paper.opacity(0.45))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var proLockedState: some View {
        VStack(spacing: 16) {
            Image(systemName: "star.circle")
                .font(.system(size: 42, weight: .light))
                .foregroundStyle(Color.lime.opacity(0.85))
            Text("Track trains with GO Rider Pro")
                .font(.headline)
                .foregroundStyle(Color.paper.opacity(0.85))
            Text("Save trains on the Tracked tab, follow them with Live Activities, and keep platform numbers visible across the app.")
                .font(.subheadline)
                .foregroundStyle(Color.paper.opacity(0.45))
                .multilineTextAlignment(.center)
                .padding(.horizontal, 40)
            Button("Unlock GO Rider Pro") {
                entitlementManager.presentPaywall(source: .tracking, bypassSessionLimit: true)
            }
            .font(.system(size: 16, weight: .bold))
            .foregroundStyle(Color.contrastTextOnLime)
            .padding(.horizontal, 22)
            .frame(height: 48)
            .background(Color.lime, in: Capsule())
            .padding(.top, 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var trackedList: some View {
        ScrollView {
            LazyVStack(spacing: 0) {
                HStack {
                    Text("\(tracker.savedTrips.count) tracked")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(Color.paper.opacity(0.55))
                    Spacer()
                }
                .padding(.horizontal, isPadLayout ? 24 : FlightyTheme.horizontalPadding)
                .padding(.top, 8)
                .padding(.bottom, 12)

                ForEach(Array(tracker.savedTrips.enumerated()), id: \.element.id) { index, payload in
                    if let from = station(for: payload.fromCode, name: payload.fromName),
                       let to = station(for: payload.toCode, name: payload.toName) {
                        let trip = goTrip(from: payload)
                        let isCompleted = now >= payload.arrivalDate

                        GoTripCard(
                            trip: trip,
                            from: from,
                            to: to,
                            routeFare: nil,
                            allowsExpansion: true,
                            isHero: index == 0 && !isCompleted,
                            onOpenTripDetail: {
                                detailSelection = TripDetailSelection(
                                    id: trip.id,
                                    trip: trip,
                                    from: from,
                                    to: to
                                )
                            }
                        )
                        .opacity(isCompleted ? 0.4 : 1)
                        .frame(maxWidth: isPadLayout ? 920 : .infinity, alignment: .center)
                        .padding(.horizontal, isPadLayout ? 24 : FlightyTheme.horizontalPadding)
                        .padding(.bottom, 12)
                        .accessibilityHint(isCompleted ? "Completed trip" : "")
                    }
                }
            }
            .padding(.bottom, 24)
        }
        .scrollContentBackground(.hidden)
        .background(Color.ink)
        .refreshable {
            await tracker.refreshFromUserPull(now: now)
        }
    }

    /// Builds a board-style GoTrip from a saved tracking payload.
    private func goTrip(from payload: TripReminderPayload) -> GoViewModel.GoTrip {
        let minutes = max(1, Int(round(payload.arrivalDate.timeIntervalSince(payload.departureDate) / 60)))
        let completed = now >= payload.arrivalDate
        let mode: GoViewModel.ServiceMode = payload.mode.lowercased() == "bus" ? .bus : .train

        return GoViewModel.GoTrip(
            tripNumber: payload.tripNumber,
            lineCode: payload.lineCode,
            lineName: payload.lineName,
            departDate: payload.departureDate,
            arrivalDate: payload.arrivalDate,
            duration: FlightyTheme.durationLabel(minutes: minutes),
            platform: platformNumber(from: payload.platformText),
            likelyPlatform: nil,
            likelyPlatformConfidence: nil,
            likelyPlatformSampleSize: nil,
            status: completed ? .departed : .onTime,
            statusDetail: payload.statusDetail,
            mode: mode,
            timelineStops: nil
        )
    }

    private func platformNumber(from raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw
            .replacingOccurrences(of: "Platform ", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "Scheduled platform ", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "Predicted platform ", with: "", options: .caseInsensitive)
            .replacingOccurrences(of: "Plat ", with: "", options: .caseInsensitive)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    /// Prefer stop code; fall back to display-name match for older saved payloads.
    private func station(for code: String, name: String) -> GOStation? {
        if let exact = GOStation.station(forStopCode: code) {
            return exact
        }
        let needle = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return nil }
        return GOStation.all.first {
            $0.displayName.caseInsensitiveCompare(needle) == .orderedSame
                || $0.contextMenuName.caseInsensitiveCompare(needle) == .orderedSame
        }
    }
}
