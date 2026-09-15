//
//  MyTrainsView.swift
//  Go Transit-Tracker
//

import SwiftUI

/// Personal train home. It keeps planning, active tracking, and the annual
/// recap close together without treating an opened timetable as a completed ride.
struct MyTrainsView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var navigation: AppShellNavigationModel
    @ObservedObject private var tracker = TrainTrackingManager.shared
    @ObservedObject private var history = TransitHistoryStore.shared
    @State private var isPresentingSearch = false
    @State private var isPresentingRecap = false

    private var currentYear: Int { Calendar.current.component(.year, from: Date()) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header
                    journeyActions
                    trackingSection
                    recapCard
                }
                .padding(.horizontal, 20)
                .padding(.top, 16)
                .padding(.bottom, 108)
            }
            .background(Color(.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("My Trains")
            .navigationBarTitleDisplayMode(.large)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { isPresentingSearch = true } label: {
                        Image(systemName: "magnifyingglass")
                    }
                    .accessibilityLabel("Search trains and stations")
                }
            }
            .sheet(isPresented: $isPresentingSearch) {
                TrainSearchSheet()
                    .presentationDetents([.large])
                    .presentationDragIndicator(.visible)
            }
            .sheet(isPresented: $isPresentingRecap) {
                YearInTransitView(year: currentYear)
                    .presentationDetents([.medium, .large])
                    .presentationDragIndicator(.visible)
            }
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Your next move")
                .font(.title2.weight(.bold))
            Text("Plan a GO trip, follow a train live, or revisit your year in transit.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
        }
    }

    private var journeyActions: some View {
        HStack(spacing: 12) {
            Button {
                navigation.focusSchedule()
            } label: {
                Label("Plan a trip", systemImage: "arrow.triangle.swap")
                    .frame(maxWidth: .infinity, minHeight: 52)
            }
            .buttonStyle(.borderedProminent)
            .tint(Color.lime)
            .accessibilityHint("Opens the from and to station planner")

            Button { isPresentingSearch = true } label: {
                Image(systemName: "magnifyingglass")
                    .frame(width: 52, height: 52)
            }
            .buttonStyle(.bordered)
            .accessibilityLabel("Search")
        }
    }

    @ViewBuilder
    private var trackingSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("TRACKING")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .tracking(1)
                Spacer()
                Button("See all") { navigation.focusTracked() }
                    .font(.subheadline.weight(.semibold))
            }

            if let payload = tracker.activeTrackingPayload {
                activeTripCard(payload)
            } else if let payload = tracker.savedTrips.first {
                savedTripCard(payload)
            } else {
                ContentUnavailableView(
                    "No train being tracked",
                    systemImage: "train.side.front.car",
                    description: Text("Track a trip from its timetable card to keep platform updates close by."))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 24)
                .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
    }

    private func activeTripCard(_ payload: TripReminderPayload) -> some View {
        Button { navigation.focusTracked() } label: {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    GOTransitLogoImage(height: 18)
                    Text(payload.tripNumber.map { "Trip \($0)" } ?? payload.lineName)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text(payload.statusLabel)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color.lime)
                }
                Text(payload.routeLabel)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.primary)
                HStack {
                    Label(payload.departureDate.formatted(date: .omitted, time: .shortened), systemImage: "clock")
                    Spacer()
                    if let platform = payload.platformText, !platform.isEmpty {
                        Text(platform)
                            .font(.subheadline.weight(.bold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(Color.lime.opacity(0.22), in: Capsule())
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Tracked train \(payload.routeLabel), \(payload.statusLabel)")
    }

    private func savedTripCard(_ payload: TripReminderPayload) -> some View {
        // Resolve off the Text interpolation so SwiftUI doesn’t treat `trackedDate`
        // as an ObservedObject Binding key-path.
        let trackedWhen = tracker.trackedDate(for: payload.id)?
            .formatted(date: .abbreviated, time: .shortened) ?? "recently"
        return Button { navigation.focusTracked() } label: {
            VStack(alignment: .leading, spacing: 8) {
                Label("Saved train", systemImage: "star.fill")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(Color.lime)
                Text(payload.routeLabel)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.primary)
                Text("Tracked \(trackedWhen)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(.secondarySystemBackground), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var recapCard: some View {
        Button { isPresentingRecap = true } label: {
            let summary = history.summary(for: currentYear)
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("YOUR YEAR IN TRANSIT")
                        .font(.caption.weight(.semibold))
                        .tracking(1)
                    Spacer()
                    Image(systemName: "arrow.up.right")
                }
                Text("\(currentYear)")
                    .font(.system(size: 42, weight: .light, design: .rounded))
                HStack(spacing: 20) {
                    recapMetric("Rides", value: "\(summary.rideCount)")
                    recapMetric("Distance", value: "\(Int(summary.distanceKilometres.rounded())) km")
                    recapMetric("Lines", value: "\(summary.lineCount)")
                }
                Text(summary.rideCount == 0 ? "Your completed tracked rides will appear here." : "See your routes, time on GO, and the places you travelled.")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.8))
            }
            .foregroundStyle(.white)
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                LinearGradient(colors: [Color(hex: "#003F2D"), Color(hex: "#006847")], startPoint: .topLeading, endPoint: .bottomTrailing),
                in: RoundedRectangle(cornerRadius: 20, style: .continuous)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Your year in transit, \(history.summary(for: currentYear).rideCount) completed rides")
    }

    private func recapMetric(_ label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.caption).foregroundStyle(.white.opacity(0.68))
            Text(value).font(.headline.weight(.bold))
        }
    }
}

struct YearInTransitView: View {
    let year: Int
    @ObservedObject private var history = TransitHistoryStore.shared

    var body: some View {
        let summary = history.summary(for: year)
        NavigationStack {
            List {
                Section("\(year) recap") {
                    LabeledContent("Completed rides", value: "\(summary.rideCount)")
                    LabeledContent("Distance", value: "\(Int(summary.distanceKilometres.rounded())) km")
                    LabeledContent("Time on GO", value: duration(summary.rideDuration))
                    LabeledContent("Stations", value: "\(summary.stationCount)")
                    LabeledContent("Lines", value: "\(summary.lineCount)")
                    if let route = summary.mostRiddenRoute {
                        LabeledContent("Most-ridden route", value: route)
                    }
                }
                if summary.rideCount == 0 {
                    Section {
                        Text("Completed tracked rides will build this recap automatically.")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Your Year in Transit")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func duration(_ interval: TimeInterval) -> String {
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = [.hour, .minute]
        formatter.unitsStyle = .abbreviated
        return formatter.string(from: interval) ?? "0m"
    }
}
