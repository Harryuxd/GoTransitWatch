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
    var showsLaterDeparturePlaceholders = false
    let onTap: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.locale) private var locale

    private var primaryDeparture: NearbyBusDeparture? { showsCountdown ? departures.first : nil }
    private var laterDepartures: ArraySlice<NearbyBusDeparture> {
        departures.dropFirst(primaryDeparture == nil ? 0 : 1).prefix(NearbyBusPlanner.laterDeparturesPerBus)
    }
    private var laterPlaceholderCount: Int {
        showsLaterDeparturePlaceholders ? NearbyBusPlanner.laterDeparturesPerBus - laterDepartures.count : 0
    }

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
                    if let departure = primaryDeparture {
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

            if !laterDepartures.isEmpty || laterPlaceholderCount > 0 {
                ViewThatFits(in: .horizontal) {
                    departureTimes
                    ScrollView(.horizontal) {
                        departureTimes
                    }
                    .scrollIndicators(.hidden)
                }
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var departureTimes: some View {
        HStack(spacing: 10) {
            ForEach(laterDepartures) { departure in
                ShellBusDepartureTime(departure: departure.date, now: now, timeFormat: timeFormat,
                                      route: bus.route, allowsRelativeTime: showsCountdown)
            }
            ForEach(0..<laterPlaceholderCount, id: \.self) { _ in
                ShellSkeleton.block(width: 44, height: 14)
                    .shimmering()
                    .accessibilityHidden(true)
            }
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    private var spoken: String {
        let visibleCount = laterDepartures.count + (primaryDeparture == nil ? 0 : 1)
        let calendar = NearbyBusProvider.serviceCalendar
        let time = departures.prefix(visibleCount).map { departure in
            let clock = departure.date.formattedTransitTime(using: timeFormat)
            guard !calendar.isDate(departure.date, inSameDayAs: now) else { return clock }
            let weekday = departure.date.formatted(.dateTime.weekday(.wide).locale(locale))
            return "\(weekday) \(clock)"
        }.joined(separator: ", ")
        return String(localized: "Route \(bus.route) to \(bus.destination), departs \(time) from \(bus.stop.name)", comment: "VoiceOver label for a bus. Do not translate the route code or stop names.")
    }
}

/// The compact version of the list countdown used in bus departure rows.
struct ShellBusDepartureTime: View {
    @Environment(\.locale) private var locale

    let departure: Date
    let now: Date
    let timeFormat: AppSettings.TimeFormat
    let route: String
    var allowsRelativeTime = true

    private var label: AttributedString {
        guard allowsRelativeTime, ShellBusBoard.showsRelativeTime(until: departure, now: now) else {
            return AttributedString(departure.formattedTransitTime(using: timeFormat))
        }
        let minutes = max(1, Int(ceil(departure.timeIntervalSince(now) / 60)))
        let formatted = Duration.seconds(minutes * 60).formatted(
            .units(allowed: [.hours, .minutes], width: .narrow).locale(locale).attributed
        )
        var result = AttributedString()
        for run in formatted.runs {
            let value = String(formatted[run.range].characters)
            var part = AttributedString(value)
            if run.measurement == .unit {
                let abbreviation = locale.language.languageCode?.identifier == "en"
                    ? (run.durationField == .hours ? " HR" : " MIN")
                    : value.uppercased(with: locale)
                part = AttributedString(abbreviation)
            }
            if run.measurement == .unit || (minutes >= 60 && run.durationField == .minutes) {
                part.font = .caption2.weight(.semibold)
                part.foregroundColor = ShellTheme.secondaryText
            }
            result += part
        }
        return result
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            let calendar = NearbyBusProvider.serviceCalendar
            if !calendar.isDate(departure, inSameDayAs: now) {
                let weekday = departure.formatted(.dateTime.weekday(.abbreviated).locale(locale))
                Text(verbatim: weekday.uppercased(with: locale))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
                    .background(BusRouteTint.whiteTextFill(route), in: RoundedRectangle(cornerRadius: 3))
            }
            Text(label)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(ShellTheme.primaryText)
                .monospacedDigit()
        }
        .padding(.leading, ShellTripListLayout.accentBarWidth + 6)
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2)
                .fill(GOBusRouteColor.fill(for: route))
                .frame(width: ShellTripListLayout.accentBarWidth)
                .accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
        .fixedSize()
    }
}

struct ShellBusTimeColumn: View {
    @Environment(\.locale) private var locale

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
                    let weekday = departure.formatted(.dateTime.weekday(.wide).locale(locale))
                    Text(verbatim: weekday.uppercased(with: locale))
                        .font(.system(size: 14, weight: .semibold))
                        .tracking(ShellTheme.sectionLabelTracking)
                        .foregroundStyle(ShellTheme.tertiaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                }
            }
            .frame(width: ShellTripListLayout.countdownWidth)
        }
    }
}

extension NearbyBus {
    /// The bus from this stop to its last one, ready for trip detail.
    func trip(for departure: NearbyBusDeparture) -> (trip: GoViewModel.GoTrip, from: GOStation, to: GOStation)? {
        trip(for: departure, includingStops: true)
    }

    /// `trip(for:)` without the stops in between, for rows: enough to check saved state and share,
    /// without parsing every stop time on each render. Build the full trip when the rider acts on it.
    func rowTrip(for departure: NearbyBusDeparture) -> (trip: GoViewModel.GoTrip, from: GOStation, to: GOStation)? {
        trip(for: departure, includingStops: false)
    }

    private func trip(for departure: NearbyBusDeparture,
                      includingStops: Bool) -> (trip: GoViewModel.GoTrip, from: GOStation, to: GOStation)? {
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
            intermediateStops: includingStops ? source.stops[(index + 1)..<(source.stops.count - 1)].map {
                .init(code: $0.code, name: name($0.code),
                      time: NearbyBusPlanner.date(of: $0)?.addingTimeInterval(shift), isMajor: $0.isMajor)
            } : []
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
