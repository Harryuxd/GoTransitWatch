//
//  ShellBusJourneySection.swift
//  Go Transit-Tracker
//
//  Dense, per-leg breakdown for multi-leg bus / mixed itineraries in the trip
//  detail sheet. Renders each leg (mode badge, route, board/alight stops + times),
//  an expandable "Show N stops in between" spine, transfer waits, and an "Exit here"
//  marker at the destination — mirroring how GO Transit's planner presents a trip.
//

import SwiftUI

struct ShellBusJourneySection: View {
    let legs: [GoViewModel.JourneyLeg]
    var isAccessible: Bool = false

    @State private var expandedLegIDs: Set<String> = []

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "h:mm a"
        f.amSymbol = "AM"
        f.pmSymbol = "PM"
        return f
    }()

    var body: some View {
        ShellCard(padding: 16) {
            VStack(alignment: .leading, spacing: 14) {
                header

                VStack(alignment: .leading, spacing: 8) {
                    ForEach(Array(legs.enumerated()), id: \.element.id) { index, leg in
                        legRow(leg, isLastLeg: index == legs.count - 1)

                        if index < legs.count - 1 {
                            transferRow(after: leg, before: legs[index + 1])
                        }
                    }
                }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 8) {
            Text("JOURNEY")
                .font(.system(size: 12, weight: .semibold, design: .rounded))
                .tracking(ShellTheme.sectionLabelTracking)
                .foregroundStyle(ShellTheme.secondaryText)
            if isAccessible {
                Image(systemName: "figure.roll")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(ShellTheme.secondaryText)
                    .accessibilityLabel("Wheelchair accessible")
            }
            Spacer()
            Text(legCountLabel)
                .font(.system(size: 12, weight: .medium, design: .rounded))
                .foregroundStyle(ShellTheme.tertiaryText)
        }
    }

    private var legCountLabel: String {
        let transfers = max(0, legs.count - 1)
        if transfers == 0 { return "Direct" }
        return transfers == 1 ? "1 transfer" : "\(transfers) transfers"
    }

    // MARK: - Leg row

    @ViewBuilder
    private func legRow(_ leg: GoViewModel.JourneyLeg, isLastLeg: Bool) -> some View {
        let isExpanded = expandedLegIDs.contains(leg.id)
        HStack(alignment: .top, spacing: 12) {
            // Timeline column: dot + connecting line.
            VStack(spacing: 0) {
                Circle()
                    .fill(legTint(leg))
                    .frame(width: 10, height: 10)
                Rectangle()
                    .fill(legTint(leg).opacity(0.35))
                    .frame(width: 2)
                    .frame(maxHeight: .infinity)
            }
            .frame(width: 10)
            .padding(.top, 4)

            VStack(alignment: .leading, spacing: 8) {
                // Board stop + depart time
                stopLine(label: "Depart",
                         name: leg.boardStopName ?? leg.boardStopCode ?? "—",
                         date: leg.departDate,
                         emphasized: true)

                // Mode + route pill
                HStack(spacing: 8) {
                    GOLineBadge(lineCode: leg.lineCode, logoHeight: 14, fontSize: 10, layout: .inline)
                    if let route = routeLabel(leg) {
                        Text(route)
                            .font(.system(size: 13, weight: .medium, design: .rounded))
                            .foregroundStyle(ShellTheme.primaryText)
                            .lineLimit(1)
                    }
                }

                // Expandable "stops in between" spine
                if !leg.intermediateStops.isEmpty {
                    intermediateToggle(leg, isExpanded: isExpanded)
                    if isExpanded {
                        VStack(alignment: .leading, spacing: 7) {
                            ForEach(leg.intermediateStops) { stop in
                                intermediateStopLine(stop, tint: legTint(leg))
                            }
                        }
                        .padding(.leading, 2)
                        .transition(.opacity.combined(with: .move(edge: .top)))
                    }
                }

                if leg.intermediateStops.isEmpty {
                    Text(PassengerStopCount.label(leg.passengerStopCount))
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(ShellTheme.secondaryText)
                }

                // Alight stop + arrive time ("Exit here" at the destination)
                stopLine(label: isLastLeg ? "Exit here" : "Arrive",
                         name: leg.alightStopName ?? leg.alightStopCode ?? "—",
                         date: leg.arriveDate,
                         emphasized: isLastLeg)
            }
            .padding(.bottom, 4)
        }
    }

    private func stopLine(label: String, name: String, date: Date?, emphasized: Bool) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label.uppercased())
                .font(.system(size: 10, weight: .semibold, design: .rounded))
                .tracking(0.5)
                .foregroundStyle(ShellTheme.tertiaryText)
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(name)
                    .font(.system(size: 15, weight: emphasized ? .semibold : .regular, design: .rounded))
                    .foregroundStyle(emphasized ? ShellTheme.primaryText : ShellTheme.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if let date {
                    Text(Self.timeFormatter.string(from: date))
                        .font(.system(size: 14, weight: emphasized ? .semibold : .regular, design: .rounded))
                        .foregroundStyle(emphasized ? ShellTheme.primaryText : ShellTheme.secondaryText)
                        .monospacedDigit()
                }
            }
        }
    }

    private func intermediateToggle(_ leg: GoViewModel.JourneyLeg, isExpanded: Bool) -> some View {
        let count = leg.passengerStopCount
        return Button {
            withAnimation(.easeInOut(duration: 0.25)) {
                if isExpanded { expandedLegIDs.remove(leg.id) }
                else { expandedLegIDs.insert(leg.id) }
            }
        } label: {
            HStack(spacing: 4) {
                Text(isExpanded ? "Hide stops" : "\(PassengerStopCount.label(count)) · Show details")
                    .font(.system(size: 12, weight: .medium, design: .rounded))
                Image(systemName: "chevron.down")
                    .font(.system(size: 10, weight: .semibold))
                    .rotationEffect(.degrees(isExpanded ? 180 : 0))
            }
            .foregroundStyle(ShellTheme.accent)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isExpanded ? "Hide intermediate stops" : "Show details for \(PassengerStopCount.label(count)), including the destination")
    }

    private func intermediateStopLine(_ stop: GoViewModel.JourneyLeg.LegStop, tint: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Circle()
                .strokeBorder(tint.opacity(0.55), lineWidth: 1.5)
                .frame(width: 6, height: 6)
                .offset(y: 3)
            Text(stop.name)
                .font(.system(size: 13, weight: stop.isMajor ? .medium : .regular, design: .rounded))
                .foregroundStyle(ShellTheme.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            if let time = stop.time {
                Text(Self.timeFormatter.string(from: time))
                    .font(.system(size: 12, weight: .regular, design: .rounded))
                    .foregroundStyle(ShellTheme.tertiaryText)
                    .monospacedDigit()
            }
        }
    }

    // MARK: - Transfer row

    @ViewBuilder
    private func transferRow(after previous: GoViewModel.JourneyLeg,
                             before next: GoViewModel.JourneyLeg) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(spacing: 0) {
                Rectangle()
                    .fill(ShellTheme.tertiaryText.opacity(0.35))
                    .frame(width: 2, height: 22)
            }
            .frame(width: 10)

            HStack(spacing: 6) {
                Image(systemName: "figure.walk")
                    .font(.system(size: 12, weight: .semibold))
                Text(transferLabel(after: previous, before: next))
                    .font(.system(size: 13, weight: .medium, design: .rounded))
            }
            .foregroundStyle(ShellTheme.secondaryText)
            .padding(.vertical, 4)
            .padding(.horizontal, 10)
            .background(ShellTheme.fieldBackground, in: Capsule())
            Spacer()
        }
    }

    private func transferLabel(after previous: GoViewModel.JourneyLeg,
                               before next: GoViewModel.JourneyLeg) -> String {
        let atStop = next.boardStopName ?? previous.alightStopName
        if let arrive = previous.arriveDate, let depart = next.departDate {
            // Use reconcileCorridorTravelDates to handle midnight boundary correctly
            let (reconciledArrive, reconciledDepart) = TransitDateParser.reconcileCorridorTravelDates(
                departure: arrive,
                arrival: depart,
                maxPlausibleMinutes: 12 * 60  // 12 hour max wait is reasonable
            )
            let wait = max(0, Int(reconciledDepart.timeIntervalSince(reconciledArrive) / 60))
            if wait > 0 {
                if let atStop { return "Transfer at \(atStop) · \(wait) min wait" }
                return "\(wait) min transfer wait"
            }
        }
        if let atStop { return "Transfer at \(atStop)" }
        return "Transfer"
    }

    // MARK: - Helpers

    private func routeLabel(_ leg: GoViewModel.JourneyLeg) -> String? {
        if let name = leg.lineName, !name.isEmpty { return name }
        if let code = leg.lineCode, !code.isEmpty {
            return leg.mode == .bus ? "Route \(code)" : code
        }
        return nil
    }

    private func legTint(_ leg: GoViewModel.JourneyLeg) -> Color {
        leg.mode == .bus ? Color("TransitGreen") : ShellTheme.accent
    }
}
