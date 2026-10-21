import SwiftUI

/// Vehicle legs share the stop spine used in Routes and My Trips. Connection
/// time is labelled separately from walking so waiting is not presented as a walk.
struct ShellBusJourneySection: View {
    let legs: [GoViewModel.JourneyLeg]
    var isAccessible: Bool = false
    var firstBoardingPlatform: String? = nil
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @Environment(\.scenePhase) private var scenePhase
    @State private var boardingPlatforms: [String: String] = [:]
    @State private var expandedLegIDs: Set<String> = []

    var body: some View {
        ShellCard(padding: 16) {
            VStack(alignment: .leading, spacing: 16) {

                ForEach(Array(legs.enumerated()), id: \.element.id) { index, leg in
                    legRow(leg)
                    if index < legs.count - 1 {
                        VStack(spacing: 12) {
                            transferDivider
                            connection(after: leg, before: legs[index + 1])
                            transferDivider
                        }
                    }
                }
            }
        }
        .task(id: PlatformRefreshID(legs: legs, enabled: shouldRefreshPlatforms)) {
            boardingPlatforms = [:]
            guard shouldRefreshPlatforms else { return }
            while !Task.isCancelled {
                let platforms = await JourneyBoardingPlatforms.load(legs: legs)
                guard !Task.isCancelled else { return }
                boardingPlatforms = platforms
                do { try await Task.sleep(for: .seconds(15)) } catch { return }
            }
        }
    }

    private struct PlatformRefreshID: Hashable {
        let legs: [GoViewModel.JourneyLeg]
        let enabled: Bool
    }

    private var shouldRefreshPlatforms: Bool {
        scenePhase == .active && entitlementManager.hasAccess(to: .platformNumbers)
    }

    private func legRow(_ leg: GoViewModel.JourneyLeg) -> some View {
        ShellStopSpine(stops: stopItems(leg), lineColor: tint(leg), boardingDetail: AnyView(
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top, spacing: 8) {
                    if leg.mode == .bus {
                        ShellBusRouteBadge(number: leg.lineCode ?? "GO", numberSize: 13)
                    } else {
                        GOLineBadge(lineCode: leg.lineCode, logoHeight: 16, fontSize: 11, layout: .inline)
                    }
                    Text("Toward \(GOStation.compactGlanceStationName(leg.alightStopName ?? leg.alightStopCode ?? "destination"))")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(ShellTheme.primaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let depart = leg.departDate, let arrive = leg.arriveDate {
                    let minutes = max(1, Int(arrive.timeIntervalSince(depart) / 60))
                    Text("\(PassengerStopCount.label(leg.passengerStopCount)) · \(AppTheme.durationLabel(minutes: minutes)) ride")
                        .font(.system(size: 12))
                        .foregroundStyle(ShellTheme.secondaryText)
                }
                if !leg.intermediateStops.isEmpty {
                    Button {
                        withAnimation(.easeInOut(duration: 0.25)) {
                            if expandedLegIDs.contains(leg.id) { expandedLegIDs.remove(leg.id) }
                            else { expandedLegIDs.insert(leg.id) }
                        }
                    } label: {
                        Label(expandedLegIDs.contains(leg.id) ? "Hide stops" : "Show stops", systemImage: expandedLegIDs.contains(leg.id) ? "chevron.up" : "chevron.down")
                            .font(.system(size: 12, weight: .semibold))
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(ShellTheme.accent)
                }
            }
        ))
    }

    private func stopItems(_ leg: GoViewModel.JourneyLeg) -> [ShellStopItem] {
        func item(_ id: String, _ name: String, _ date: Date?, endpoint: Bool) -> ShellStopItem {
            .init(id: id, name: name, time: date?.formattedTransitTime(using: settings.timeFormat),
                  stopDate: date, isEndpoint: endpoint)
        }
        var boarding = item("board", leg.boardStopName ?? leg.boardStopCode ?? "Board here", leg.departDate, endpoint: true)
        boarding.platformText = ProFeatureGate.platformChipRawText(
            platform: boardingPlatforms[leg.id] ?? (leg.id == legs.first?.id ? firstBoardingPlatform : nil), likelyPlatform: nil,
            hasPlatformAccess: entitlementManager.hasAccess(to: .platformNumbers)
        ) ?? "--"
        boarding.isBusPlatform = leg.mode == .bus
        var stops = [boarding]
        if expandedLegIDs.contains(leg.id) {
            stops += leg.intermediateStops.enumerated().map { index, stop in
                item("\(stop.code)-\(index)", stop.name, stop.time, endpoint: false)
            }
        }
        stops.append(item("alight", leg.alightStopName ?? leg.alightStopCode ?? "Exit here", leg.arriveDate, endpoint: true))
        return stops
    }

    private var transferDivider: some View {
        Rectangle()
            .fill(ShellTheme.cardBorder)
            .frame(height: 1)
            .accessibilityHidden(true)
    }

    private func connection(after previous: GoViewModel.JourneyLeg, before next: GoViewModel.JourneyLeg) -> some View {
        let sameStop = previous.alightStopCode == next.boardStopCode
        let minutes = max(0, Int((next.departDate ?? .distantPast).timeIntervalSince(previous.arriveDate ?? .distantFuture) / 60))
        return HStack(spacing: 12) {
            VStack(spacing: 6) {
                ForEach(0..<4) { _ in Circle().fill(ShellTheme.tertiaryText.opacity(0.35)).frame(width: 5, height: 5) }
            }
            .frame(width: 16)
            VStack(alignment: .leading, spacing: 4) {
                Label(sameStop ? "Transfer at \(GOStation.compactGlanceStationName(next.boardStopName ?? "this stop"))" : "Walk to \(GOStation.compactGlanceStationName(next.boardStopName ?? "the next stop"))",
                      systemImage: sameStop ? "clock" : "figure.walk")
                    .font(.system(size: 13, weight: .medium))
                if minutes > 0 {
                    let waitLabel = AppTheme.durationLabel(minutes: minutes)
                    Text(sameStop ? "\(waitLabel) wait" : "\(waitLabel) connection time")
                        .font(.system(size: 12))
                }
            }
            .foregroundStyle(ShellTheme.secondaryText)
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    private func tint(_ leg: GoViewModel.JourneyLeg) -> Color {
        leg.mode == .bus ? GOBusRouteColor.fill(for: leg.lineCode ?? "") : (GOLine.find(code: leg.lineCode)?.displayColor ?? ShellTheme.accent)
    }
}
