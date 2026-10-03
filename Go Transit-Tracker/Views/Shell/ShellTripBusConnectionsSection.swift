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
                    TripDetailLoadingSkeleton(label: "Loading bus connections")
                } else if connections.isEmpty {
                    Text(loadError ?? "No upcoming buses from the terminal right now.")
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
        HStack(alignment: .top, spacing: 14) {
            Text(bus.route)
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(ShellTheme.primaryText)
                .frame(minWidth: 48, alignment: .leading)

            VStack(alignment: .leading, spacing: 4) {
                Text("Towards \(bus.destination)")
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(ShellTheme.primaryText)
                    .lineLimit(2)
                if let platform = bus.platform {
                    Text("Bay \(platform)")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(ShellTheme.tertiaryText)
                }
            }

            Spacer(minLength: 8)

            Text(bus.departure.formattedTransitTime(using: settings.timeFormat))
                .font(.system(size: 14, weight: .semibold))
                .monospacedDigit()
                .foregroundStyle(ShellTheme.primaryText)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .combine)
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

        do {
            let response = try await GOTransitService.shared.getNextService(stopCode: busStopCode)
            connections = StationDetailViewModel.busConnections(from: response.nextService)
            TransitDataCache.saveNextService(
                .init(stopCode: busStopCode, nextService: response.nextService, savedAt: Date())
            )
        } catch {
            if connections.isEmpty {
                loadError = "Bus connections are temporarily unavailable."
            }
        }
    }
}
