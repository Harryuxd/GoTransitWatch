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
    var showsCountdown = true
    let onTap: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    private var visibleDepartures: ArraySlice<NearbyBusDeparture> { departures.prefix(2) }

    var body: some View {
        Button(action: onTap) {
            HStack(alignment: .top, spacing: 0) {
                RoundedRectangle(cornerRadius: 2)
                    .fill(GOBusRouteColor.fill(for: bus.route))
                    .frame(width: ShellTripListLayout.accentBarWidth)
                    .padding(.vertical, 2)
                    .padding(.trailing, ShellTripListLayout.accentBarSpacing)
                    .accessibilityHidden(true)

                let layout = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
                    : AnyLayout(HStackLayout(alignment: .top, spacing: ShellTripListLayout.columnSpacing))
                layout {
                    if showsCountdown, let departure = visibleDepartures.first {
                        ShellBusTimeColumn(departure: departure.date, now: now, timeFormat: timeFormat)
                    } else if !typeSize.isAccessibilitySize {
                        Color.clear
                            .frame(width: ShellTripListLayout.countdownWidth, height: 0)
                    }
                    stopDetails
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, ShellTheme.horizontalPadding)
            .padding(.vertical, 16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isButton)
        .accessibilityLabel(spoken)
    }

    private var stopDetails: some View {
        VStack(alignment: .leading, spacing: 6) {
            BusRouteCapsule(route: bus.route)
            Text("Towards \(bus.destination)")
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(ShellTheme.primaryText)
            Text(verbatim: bus.stop.name)
                .font(.subheadline)
                .foregroundStyle(ShellTheme.secondaryText)

            if !visibleDepartures.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Next departures", comment: "Label above the next bus departure times in a bus row.")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ShellTheme.secondaryText)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 10) { departureTimes }
                        VStack(alignment: .leading, spacing: 4) { departureTimes }
                    }
                }
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var departureTimes: some View {
        ForEach(visibleDepartures) { departure in
            HStack(spacing: 4) {
                if !departure.isLive {
                    Image(systemName: "clock")
                }
                Text(verbatim: departure.date.formattedTransitTime(using: timeFormat))
                    .monospacedDigit()
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(ShellTheme.onTime)
            .fixedSize()
        }
    }

    private var spoken: String {
        let time = visibleDepartures.map { $0.date.formattedTransitTime(using: timeFormat) }.joined(separator: ", ")
        return String(localized: "Route \(bus.route) to \(bus.destination), departs \(time) from \(bus.stop.name)", comment: "VoiceOver label for a bus. Do not translate the route code or stop names.")
    }
}

struct ShellBusTimeColumn: View {
    let departure: Date
    let now: Date
    let timeFormat: AppSettings.TimeFormat

    var body: some View {
        if ShellBusBoard.showsRelativeTime(until: departure, now: now) {
            ShellTripListCountdownColumn(departure: departure, now: now)
        } else {
            VStack(spacing: 3) {
                Text(verbatim: departure.formattedTransitTime(using: timeFormat))
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(ShellTheme.primaryText)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                if !NearbyBusProvider.serviceCalendar.isDate(departure, inSameDayAs: now) {
                    Text(departure, format: .dateTime.weekday(.abbreviated))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ShellTheme.secondaryText)
                }
            }
            .frame(width: ShellTripListLayout.countdownWidth)
        }
    }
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
