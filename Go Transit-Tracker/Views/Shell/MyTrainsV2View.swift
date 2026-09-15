//
//  MyTrainsV2View.swift
//  Go Transit-Tracker
//
//  Light, Flighty-style "My Trains" home for the V2 shell sheet. Shows the
//  actively tracked train plus saved trains as tappable rows (duration, route,
//  status, times), a plan-a-trip prompt, and the Year in Transit (Wrapped)
//  entry. Rows open the trip-detail overlay above the tab bar.
//

import SwiftUI
import Combine

struct MyTrainsV2View: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var navigation: AppShellNavigationModel
    @ObservedObject private var tracker = TrainTrackingManager.shared
    @ObservedObject private var history = TransitHistoryStore.shared
    @Environment(\.shellBottomInset) private var bottomInset

    @State private var now = Date()

    private var currentYear: Int { Calendar.current.component(.year, from: Date()) }

    /// Active tracked train first, then saved trains (de-duplicated by id).
    private var rows: [TripReminderPayload] {
        var seen = Set<String>()
        var result: [TripReminderPayload] = []
        if let active = tracker.activeTrackingPayload {
            result.append(active)
            seen.insert(active.id)
        }
        for payload in tracker.savedTrips where !seen.contains(payload.id) {
            result.append(payload)
            seen.insert(payload.id)
        }
        return result
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header

                if rows.isEmpty {
                    emptyState
                } else {
                    VStack(spacing: 12) {
                        ForEach(rows, id: \.id) { payload in
                            tripRow(payload)
                        }
                    }
                }

                planPrompt
                wrappedCard
            }
            .padding(.horizontal, ShellTheme.horizontalPadding)
            .padding(.top, 4)
            .padding(.bottom, bottomInset + 12)
        }
        .scrollIndicators(.hidden)
        .onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) { value in
            now = value
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .firstTextBaseline) {
            Text("My Trains")
                .font(.system(size: 30, weight: .bold))
                .foregroundStyle(ShellTheme.primaryText)
            Spacer()
        }
    }

    // MARK: - Trip row (Flighty "My Flights" style)

    private func tripRow(_ payload: TripReminderPayload) -> some View {
        let isActive = tracker.activeTrackingPayload?.id == payload.id
        let completed = now >= payload.arrivalDate
        let minutes = max(1, Int(round(payload.arrivalDate.timeIntervalSince(payload.departureDate) / 60)))
        let (statusText, statusColor) = statusPresentation(for: payload, isActive: isActive, completed: completed)

        return Button {
            openDetail(for: payload)
        } label: {
            HStack(alignment: .center, spacing: 14) {
                // Duration column (Flighty's big "1h 16m").
                VStack(alignment: .leading, spacing: 2) {
                    Text(FlightyTheme.durationLabel(minutes: minutes))
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(ShellTheme.primaryText)
                    Text(payload.tripNumber.map { "Trip \($0)" } ?? FlightyTheme.lineChipTitle(payload.lineName))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(ShellTheme.tertiaryText)
                        .lineLimit(1)
                }
                .frame(width: 96, alignment: .leading)

                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 8) {
                        lineDot(payload)
                        Text(payload.routeLabel)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(ShellTheme.primaryText)
                            .lineLimit(1)
                        Spacer(minLength: 4)
                        Text(statusText)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(statusColor)
                            .lineLimit(1)
                    }

                    HStack(spacing: 6) {
                        stationTime(code: payload.fromCode, time: payload.departureDate, symbol: "arrow.up.right")
                        stationTime(code: payload.toCode, time: payload.arrivalDate, symbol: "arrow.down.right")
                    }
                }
            }
        }
        .buttonStyle(.plain)
        .padding(14)
        .background(ShellTheme.cardBackground, in: RoundedRectangle(cornerRadius: ShellTheme.cardRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: ShellTheme.cardRadius, style: .continuous)
                .stroke(isActive ? ShellTheme.accent.opacity(0.55) : ShellTheme.cardBorder, lineWidth: isActive ? 1.5 : 1)
        }
        .opacity(completed ? 0.55 : 1)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(payload.routeLabel), \(statusText)")
        .accessibilityHint("Opens trip detail")
    }

    private func lineDot(_ payload: TripReminderPayload) -> some View {
        Circle()
            .fill(Color(hex: GOLine.find(code: payload.lineCode)?.color ?? "#00853F"))
            .frame(width: 9, height: 9)
    }

    private func stationTime(code: String, time: Date, symbol: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: symbol)
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(ShellTheme.accent)
            Text(code)
                .font(.system(size: 12, weight: .bold, design: .monospaced))
                .foregroundStyle(ShellTheme.secondaryText)
            Text(timeString(time))
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(ShellTheme.primaryText)
        }
        .padding(.trailing, 6)
    }

    // MARK: - Plan + Wrapped

    private var planPrompt: some View {
        Button {
            navigation.selectedSection = .trips
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "arrow.triangle.swap")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(ShellTheme.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Plan a trip")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(ShellTheme.primaryText)
                    Text("Pick FROM and TO, browse the full-day schedule")
                        .font(.system(size: 12))
                        .foregroundStyle(ShellTheme.secondaryText)
                        .lineLimit(1)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(ShellTheme.tertiaryText)
            }
            .padding(16)
            .background(ShellTheme.sheetSecondaryBackground, in: RoundedRectangle(cornerRadius: ShellTheme.cardRadius, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var wrappedCard: some View {
        let summary = history.summary(for: currentYear)
        return Button {
            navigation.presentWrapped(year: currentYear)
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("YOUR YEAR IN TRANSIT")
                        .font(.system(size: 12, weight: .semibold))
                        .tracking(1)
                        .foregroundStyle(.white.opacity(0.85))
                    Spacer()
                    Image(systemName: "arrow.up.right")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(.white.opacity(0.85))
                }
                Text("\(currentYear)")
                    .font(.system(size: 40, weight: .light, design: .rounded))
                    .foregroundStyle(.white)
                HStack(spacing: 22) {
                    metric("Rides", "\(summary.rideCount)")
                    metric("Distance", "\(Int(summary.distanceKilometres.rounded())) km")
                    metric("Stations", "\(summary.stationCount)")
                }
            }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                LinearGradient(
                    colors: [Color(hex: "#003F2D"), Color(hex: "#006847")],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: RoundedRectangle(cornerRadius: ShellTheme.cardRadius, style: .continuous)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Your year in transit, \(summary.rideCount) rides")
    }

    private func metric(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.7))
            Text(value)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(.white)
        }
    }

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: "train.side.front.car")
                .font(.system(size: 34, weight: .light))
                .foregroundStyle(ShellTheme.accent)
            Text("No trains yet")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(ShellTheme.primaryText)
            Text("Track a train from its timetable card and it shows up here with live platform updates.")
                .font(.system(size: 13))
                .foregroundStyle(ShellTheme.secondaryText)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 20)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .background(ShellTheme.sheetSecondaryBackground, in: RoundedRectangle(cornerRadius: ShellTheme.cardRadius, style: .continuous))
    }

    // MARK: - Helpers

    private func statusPresentation(
        for payload: TripReminderPayload,
        isActive: Bool,
        completed: Bool
    ) -> (String, Color) {
        if completed { return ("Arrived", ShellTheme.tertiaryText) }
        if isActive, let motion = tracker.motionLabel, !motion.isEmpty {
            return (motion, ShellTheme.accent)
        }
        let label = payload.statusLabel.isEmpty ? "On Time" : payload.statusLabel
        let color: Color = label.lowercased().contains("delay") ? ShellTheme.late : ShellTheme.onTime
        return (label, color)
    }

    private func timeString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_CA_POSIX")
        formatter.dateFormat = settings.timeFormat.dateFormat
        return formatter.string(from: date)
    }

    private func openDetail(for payload: TripReminderPayload) {
        guard let selection = ShellTripFactory.selection(from: payload, now: now) else { return }
        navigation.presentTripDetail(selection)
    }
}
