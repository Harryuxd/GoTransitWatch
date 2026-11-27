//
//  NearbyBusRow.swift
//  Go Transit-Tracker
//
//  One nearby GO bus: route, destination, where to board and when.
//

import SwiftUI

struct NearbyBusRow: View {
    let bus: NearbyBus
    let departures: [NearbyBusDeparture]
    let now: Date
    let timeFormat: AppSettings.TimeFormat
    let onTap: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        Button(action: onTap) {
            let layout = typeSize.isAccessibilitySize
                ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
            layout {
                BusRouteCapsule(route: bus.route)
                    .frame(minWidth: 84, alignment: .leading)
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: bus.destination)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(ShellTheme.primaryText)
                    Text(verbatim: bus.stop.name)
                        .font(.footnote)
                        .foregroundStyle(ShellTheme.secondaryText)
                    // Not a Label: in a List its icon takes a wide column.
                    HStack(spacing: 4) {
                        Image(systemName: bus.stop.walkMinutes == nil ? "location" : "figure.walk")
                        Text(verbatim: bus.stop.proximityText)
                    }
                        .font(.caption)
                        .foregroundStyle(ShellTheme.secondaryText)
                }
                .multilineTextAlignment(.leading)
                .frame(maxWidth: .infinity, alignment: .leading)
                if let next = departures.first {
                    VStack(alignment: typeSize.isAccessibilitySize ? .leading : .trailing, spacing: 2) {
                        Text(verbatim: countdown(next.date))
                            .font(.system(.title3, design: .rounded, weight: .bold))
                            .foregroundStyle(next.isLive ? ShellTheme.onTime : ShellTheme.primaryText)
                        Text(verbatim: departures.prefix(2).map { $0.date.formattedTransitTime(using: timeFormat) }.joined(separator: ", "))
                            .font(.caption2)
                            .foregroundStyle(ShellTheme.secondaryText)
                    }
                    .monospacedDigit()
                    .lineLimit(1)
                    .layoutPriority(1)
                }
            }
            .padding(.horizontal, ShellTheme.horizontalPadding)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(spoken)
    }

    private func countdown(_ date: Date) -> String {
        let minutes = max(0, Int(date.timeIntervalSince(now) / 60))
        if minutes < 1 { return String(localized: "Now", comment: "Live Activity countdown value when the event is happening now") }
        return Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .narrow))
    }

    private var spoken: String {
        let time = departures.first?.date.formattedTransitTime(using: timeFormat) ?? ""
        let base = String(localized: "Route \(bus.route) to \(bus.destination), departs \(time) from \(bus.stop.name)", comment: "VoiceOver label for a bus. Do not translate the route code or stop names.")
        return "\(base), \(bus.stop.proximityText)"
    }
}

extension NearbyBusStop {
    /// "About 4 min walk" close by, otherwise just how far it is.
    var proximityText: String { GOStopProximity.text(forDistance: distance) }
}

extension NearbyBus {
    /// The bus from this stop to its last one, ready for trip detail.
    func trip(for departure: NearbyBusDeparture) -> (trip: GoViewModel.GoTrip, from: GOStation, to: GOStation)? {
        guard let source = departure.trip, let index = departure.boardIndex, index < source.stops.count - 1,
              let board = NearbyBusPlanner.date(of: source.stops[index]),
              let last = source.stops.last, let arrival = NearbyBusPlanner.date(of: last) else { return nil }
        let catalog = GOStopSearchCatalog.shared
        func name(_ code: String) -> String { catalog.entry(forCode: code)?.name ?? code }
        func station(_ code: String) -> GOStation {
            catalog.resolveStation(forCode: code) ?? .transient(code: code, name: name(code), locationType: nil)
        }
        // A late bus is late at its later stops too.
        let shift = departure.date.timeIntervalSince(board)
        let leg = GoViewModel.JourneyLeg(
            mode: .bus, lineCode: source.lineCode, lineName: nil, tripNumber: source.number,
            boardStopCode: source.stops[index].code, boardStopName: name(source.stops[index].code),
            alightStopCode: last.code, alightStopName: name(last.code),
            departDate: departure.date, arriveDate: arrival.addingTimeInterval(shift),
            intermediateStops: source.stops[(index + 1)..<(source.stops.count - 1)].map {
                .init(code: $0.code, name: name($0.code),
                      time: NearbyBusPlanner.date(of: $0)?.addingTimeInterval(shift), isMajor: $0.isMajor)
            }
        )
        let minutes = max(0, Int(arrival.timeIntervalSince(board) / 60))
        let trip = GoViewModel.GoTrip(
            tripNumber: source.number, lineCode: source.lineCode, lineName: nil,
            departDate: departure.date, arrivalDate: arrival.addingTimeInterval(shift),
            duration: minutes < 60 ? "\(minutes)m" : "\(minutes / 60)h \(minutes % 60)m",
            platform: departure.gate, likelyPlatform: nil, likelyPlatformConfidence: nil,
            likelyPlatformSampleSize: nil, status: shift >= 120 ? .delayed : .scheduled, statusDetail: nil,
            mode: .bus, timelineStops: nil, journeyLegs: [leg]
        )
        return (trip, station(source.stops[index].code), station(last.code))
    }
}
