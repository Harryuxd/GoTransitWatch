//
//  ShellTripBusConnectionsSection.swift
//  Go Transit-Tracker
//
//  Upcoming buses at a paired GO bus terminal (Union, Brampton) on trip detail.
//

import SwiftUI

struct ShellTripBusConnectionsSection: View {
    @EnvironmentObject private var settings: AppSettings

    let railStopCode: String
    let subtitle: String

    @State private var connections: [StationDetailViewModel.BusConnection] = []
    @State private var isLoading = true
    @State private var loadError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 12) {
                Text("Bus connections")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(ShellTheme.primaryText)

                Text(subtitle)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(ShellTheme.secondaryText)

                if isLoading && connections.isEmpty {
                    TripDetailLoadingSkeleton(label: String(localized: "Loading bus connections"))
                } else if connections.isEmpty {
                    Text(loadError ?? String(localized: "No upcoming buses from the terminal right now."))
                        .font(.system(size: 13))
                        .foregroundStyle(ShellTheme.secondaryText)
                } else {
                    ForEach(connections.prefix(6)) { bus in
                        busRow(bus)
                        if bus.id != connections.prefix(6).last?.id {
                            Divider().overlay(ShellTheme.cardBorder)
                        }
                    }
                }
            }
            .padding(18)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(ShellTheme.cardBackground, in: RoundedRectangle(cornerRadius: ShellTheme.cardRadius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: ShellTheme.cardRadius, style: .continuous)
                .stroke(ShellTheme.cardBorder, lineWidth: 1)
        }
        .task(id: railStopCode) {
            await loadConnections()
        }
    }

    private func busRow(_ bus: StationDetailViewModel.BusConnection) -> some View {
        ShellBusConnectionRow(bus: bus)
    }

    private func loadConnections() async {
        guard let busStopCode = StationDetailViewModel.connectingBusNextServiceStopCode(forRailStop: railStopCode) else {
            isLoading = false
            return
        }
        isLoading = true
        loadError = nil
        defer { isLoading = false }

        if let cached = TransitDataCache.loadNextService(stopCode: busStopCode) {
            connections = StationDetailViewModel.busConnections(from: cached.nextService)
        }

        // Union's terminal board has the zones and gates riders see on the signs.
        async let unionBoard: [UnionBusDeparture] = busStopCode == "02300"
            ? ((try? await UnionBusDeparturesClient().load()) ?? []) : []
        do {
            let response = try await GOTransitService.shared.getNextService(stopCode: busStopCode)
            connections = StationDetailViewModel.busConnections(from: response.nextService)
            TransitDataCache.saveNextService(
                .init(stopCode: busStopCode, nextService: response.nextService, savedAt: Date())
            )
        } catch {
            if connections.isEmpty {
                loadError = String(localized: "Bus connections are temporarily unavailable.")
            }
        }
        let board = await unionBoard
        if !board.isEmpty {
            connections = Self.addingUnionBoarding(to: connections, from: board)
        }
    }

    /// Zone and gate (and the branch letter, e.g. 21C) from Union's bus board, matched by trip number.
    static func addingUnionBoarding(to connections: [StationDetailViewModel.BusConnection],
                                    from board: [UnionBusDeparture]) -> [StationDetailViewModel.BusConnection] {
        connections.map { bus in
            guard let trip = bus.tripNumber?.trimmingCharacters(in: .whitespacesAndNewlines), !trip.isEmpty,
                  let row = board.first(where: { $0.tripNumber == trip }) else { return bus }
            return StationDetailViewModel.BusConnection(
                id: bus.id,
                route: UnionBusDeparture.specificLineCode(board: bus.route, timetable: row.lineCode),
                destination: bus.destination,
                departure: bus.departure,
                platform: row.boardingChipText ?? bus.platform,
                tripNumber: bus.tripNumber
            )
        }
    }
}

/// One boarding row shared by station details and trip-detail bus connections.
struct ShellBusConnectionRow: View {
    let bus: StationDetailViewModel.BusConnection
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            JourneyBusRouteBadge(number: bus.route, size: 40)

            VStack(alignment: .leading, spacing: 6) {
                Text("Towards \(bus.destination)")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(ShellTheme.primaryText)
                    .lineLimit(2)
                if let platform = bus.platform, ShellPlatformChip.displayLabel(platform, isBus: true) != nil {
                    ShellPlatformChip(platformText: platform, isBus: true, style: .filled, listRow: true)
                }
            }
            .padding(.top, 2)

            Spacer(minLength: 8)

            Text(bus.departure.formattedTransitTime(using: settings.timeFormat))
                .font(.system(size: 14, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(ShellTheme.primaryText)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
    }
}
