//
//  ShellMapBusStops.swift
//  Go Transit-Tracker
//
//  Bus stops, next-bus badges ("12 · 4m") and direction chevrons for the
//  persistent shell map.
//

import CoreLocation
import SwiftUI

/// The next bus of one route at a stop.
struct MapBusArrival: Hashable {
    let route: String
    let date: Date
    var isLive = false
}

/// A GO bus stop drawn on the map.
struct MapBusStop: Identifiable, Equatable {
    let id: String
    let name: String
    let coordinate: CLLocationCoordinate2D
    /// Soonest first. Shown as badges above the pin when `showsBadges`.
    var arrivals: [MapBusArrival] = []
    /// Route colour for the pin; nil uses GO blue.
    var lineCode: String?
    /// Nearby stops and journey board stops get full pins with badges; the rest of a
    /// route's stops are small dots so a 40-stop route stays readable.
    var isProminent = false
    /// GO stop code, when tapping the pin can open the stop's departures.
    var stopCode: String?

    /// Set by the map when this stop's badges would cover another's at the current zoom.
    var badgesHidden = false

    var showsBadges: Bool { isProminent && !badgesHidden && !arrivals.isEmpty }

    static func == (lhs: MapBusStop, rhs: MapBusStop) -> Bool {
        lhs.id == rhs.id && lhs.name == rhs.name && lhs.arrivals == rhs.arrivals
            && lhs.lineCode == rhs.lineCode && lhs.isProminent == rhs.isProminent
            && lhs.badgesHidden == rhs.badgesHidden && lhs.stopCode == rhs.stopCode
            && lhs.coordinate.latitude == rhs.coordinate.latitude
            && lhs.coordinate.longitude == rhs.coordinate.longitude
    }

    private static func coordinate(for code: String) -> CLLocationCoordinate2D? {
        guard let point = GOStopCoordinateDirectory.coordinate(forCode: code) else { return nil }
        let coordinate = CLLocationCoordinate2D(latitude: point.latitude, longitude: point.longitude)
        return CLLocationCoordinate2DIsValid(coordinate) ? coordinate : nil
    }

    /// Nearby stops with each route's next bus. One pin per stop.
    static func stops(fromNearby buses: [NearbyBus], now: Date = Date()) -> [MapBusStop] {
        var order: [String] = []
        var byStop: [String: MapBusStop] = [:]
        for bus in buses {
            let stop = bus.stop
            let coordinate = CLLocationCoordinate2D(latitude: stop.latitude, longitude: stop.longitude)
            guard CLLocationCoordinate2DIsValid(coordinate) else { continue }
            if byStop[stop.code] == nil {
                order.append(stop.code)
                byStop[stop.code] = MapBusStop(id: "nearby-\(stop.code)", name: stop.name, coordinate: coordinate,
                                               isProminent: true, stopCode: stop.code)
            }
            if let next = bus.departures.first(where: { $0.date > now.addingTimeInterval(-60) }),
               !(byStop[stop.code]?.arrivals.contains { $0.route == bus.route } ?? false) {
                byStop[stop.code]?.arrivals.append(MapBusArrival(route: bus.route, date: next.date, isLive: next.isLive))
            }
        }
        // A terminal like Square One has a stop per bay a few metres apart; their
        // badges would pile on each other. One pin per cluster, soonest buses first.
        var merged: [MapBusStop] = []
        for code in order {
            guard let stop = byStop[code] else { continue }
            if let index = merged.firstIndex(where: { MapPathArrows.distance($0.coordinate, stop.coordinate) < clusterMeters }) {
                for arrival in stop.arrivals where !merged[index].arrivals.contains(where: { $0.route == arrival.route }) {
                    merged[index].arrivals.append(arrival)
                }
            } else {
                merged.append(stop)
            }
        }
        return merged.map { stop in
            var stop = stop
            stop.arrivals.sort { $0.date < $1.date }
            return stop
        }
    }

    /// Stops closer than this share one pin.
    static let clusterMeters: Double = 250

    /// A picked route's stops. The first stop, then one about every `badgeSpacingMeters`
    /// along the way, get a pin with the next bus; the rest are dots. (Route stops carry
    /// no timepoint flag, so spacing keeps the badges readable instead.)
    static func stops(fromPatterns patterns: [RouteStopsProvider.BusPattern], route: String,
                      now: Date = Date()) -> [MapBusStop] {
        var seen = Set<String>()
        var result: [MapBusStop] = []
        for pattern in patterns {
            var lastBadge: CLLocationCoordinate2D?
            for (index, stop) in pattern.stops.enumerated() {
                let code = NearbyBusPlanner.normalizedCode(stop.code)
                guard seen.insert(code).inserted, let coordinate = coordinate(for: stop.code) else { continue }
                let next = pattern.arrivals.indices.contains(index)
                    ? pattern.arrivals[index].map(\.date).filter { $0 > now }.min() : nil
                // The last stop only takes arrivals; nobody boards there.
                let spaced = lastBadge.map { MapPathArrows.distance($0, coordinate) >= badgeSpacingMeters } ?? true
                let isProminent = next != nil && index < pattern.stops.count - 1 && (stop.isMajor || spaced)
                if isProminent { lastBadge = coordinate }
                result.append(MapBusStop(
                    id: "route-\(code)", name: stop.name, coordinate: coordinate,
                    arrivals: next.map { [MapBusArrival(route: route, date: $0)] } ?? [],
                    lineCode: route, isProminent: isProminent, stopCode: stop.code
                ))
            }
        }
        return result
    }

    /// Distance between badged stops on a picked route.
    static let badgeSpacingMeters: Double = 2_000

    /// The stops of a trip's bus legs: the boarding stop shows that bus's departure.
    static func stops(fromLegs legs: [GoViewModel.JourneyLeg]) -> [MapBusStop] {
        var seen = Set<String>()
        var result: [MapBusStop] = []
        for leg in legs where leg.mode == .bus {
            let route = leg.lineCode ?? "GO"
            let codes = [leg.boardStopCode].compactMap { $0 } + leg.intermediateStops.map(\.code)
                + [leg.alightStopCode].compactMap { $0 }
            for (index, code) in codes.enumerated() {
                let key = NearbyBusPlanner.normalizedCode(code)
                guard seen.insert(key).inserted, let coordinate = coordinate(for: code) else { continue }
                let isBoard = index == 0
                let name = isBoard ? (leg.boardStopName ?? RouteStopsProvider.name(forStopCode: code))
                    : index == codes.count - 1 ? (leg.alightStopName ?? RouteStopsProvider.name(forStopCode: code))
                    : (leg.intermediateStops.first { $0.code == code }?.name ?? RouteStopsProvider.name(forStopCode: code))
                result.append(MapBusStop(
                    id: "leg-\(leg.id)-\(key)", name: name, coordinate: coordinate,
                    arrivals: isBoard ? leg.departDate.map { [MapBusArrival(route: route, date: $0)] } ?? [] : [],
                    lineCode: route, isProminent: isBoard
                ))
            }
        }
        return result
    }

    /// A saved bus trip's stops, from its stop codes.
    static func stops(stopCodes: [String], route: String, departure: Date) -> [MapBusStop] {
        var seen = Set<String>()
        var result: [MapBusStop] = []
        for (index, code) in stopCodes.enumerated() {
            let key = NearbyBusPlanner.normalizedCode(code)
            guard seen.insert(key).inserted, let coordinate = coordinate(for: code) else { continue }
            result.append(MapBusStop(
                id: "trip-\(key)", name: RouteStopsProvider.name(forStopCode: code), coordinate: coordinate,
                arrivals: index == 0 ? [MapBusArrival(route: route, date: departure)] : [],
                lineCode: route, isProminent: index == 0
            ))
        }
        return result
    }
}

/// "Now", "4m", "1h", "1h 5m".
enum MapArrivalText {
    static func short(until date: Date, now: Date) -> String {
        let minutes = Int((date.timeIntervalSince(now) / 60).rounded(.down))
        if minutes < 1 { return String(localized: "Now", comment: "Map badge: the bus is arriving now. Keep very short.") }
        if minutes < 60 {
            return String(localized: "\(minutes)m", comment: "Map badge: minutes until the bus arrives, e.g. 4m. Keep very short.")
        }
        let hours = minutes / 60, rest = minutes % 60
        if rest == 0 {
            return String(localized: "\(hours)h", comment: "Map badge: hours until the bus arrives, e.g. 1h. Keep very short.")
        }
        return String(localized: "\(hours)h \(rest)m", comment: "Map badge: hours and minutes until the bus arrives, e.g. 1h 5m. Keep very short.")
    }
}

/// Where to draw direction chevrons along a path.
enum MapPathArrows {
    struct Arrow: Identifiable {
        let id: String
        let coordinate: CLLocationCoordinate2D
        /// Degrees clockwise from north.
        let bearing: Double
    }

    /// Chevrons every `spacing` metres, starting half a gap in, capped at `limit`.
    static func arrows(along path: [CLLocationCoordinate2D], spacing: Double, limit: Int = 40,
                       idPrefix: String) -> [Arrow] {
        guard path.count >= 2, spacing > 0 else { return [] }
        var lengths: [Double] = []
        var total = 0.0
        for index in 1..<path.count {
            let length = distance(path[index - 1], path[index])
            lengths.append(length)
            total += length
        }
        guard total > spacing * 0.5 else { return [] }
        let gap = max(spacing, total / Double(limit))
        var result: [Arrow] = []
        var target = gap / 2
        var walked = 0.0
        for index in 1..<path.count where result.count < limit {
            let length = lengths[index - 1]
            guard length > 0 else { continue }
            while target <= walked + length, result.count < limit {
                let fraction = (target - walked) / length
                let a = path[index - 1], b = path[index]
                let coordinate = CLLocationCoordinate2D(latitude: a.latitude + (b.latitude - a.latitude) * fraction,
                                                        longitude: a.longitude + (b.longitude - a.longitude) * fraction)
                result.append(Arrow(id: "\(idPrefix)-\(result.count)", coordinate: coordinate, bearing: bearing(a, b)))
                target += gap
            }
            walked += length
        }
        return result
    }

    static func distance(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        CLLocation(latitude: a.latitude, longitude: a.longitude)
            .distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
    }

    static func bearing(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        let lat1 = a.latitude * .pi / 180, lat2 = b.latitude * .pi / 180
        let deltaLon = (b.longitude - a.longitude) * .pi / 180
        let y = sin(deltaLon) * cos(lat2)
        let x = cos(lat1) * sin(lat2) - sin(lat1) * cos(lat2) * cos(deltaLon)
        return (atan2(y, x) * 180 / .pi + 360).truncatingRemainder(dividingBy: 360)
    }
}

// MARK: - Views

/// A bus-stop sign: full pin for nearby/boarding stops, a small dot for the rest.
struct MapBusStopPin: View {
    let stop: MapBusStop

    private var tint: Color {
        stop.lineCode.map { GOBusRouteColor.fill(for: $0) } ?? Color(red: 0.12, green: 0.47, blue: 0.85)
    }

    var body: some View {
        if stop.isProminent {
            JourneyGOLogo(height: 9)
                .foregroundStyle(.white)
                .frame(width: 24, height: 22)
                .background(tint, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).stroke(.white, lineWidth: 2))
                .shadow(color: .black.opacity(0.2), radius: 2, y: 1)
                .accessibilityLabel(Text("Bus stop \(stop.name)", comment: "Map pin accessibility label. Do not translate the stop name."))
        } else {
            Circle()
                .fill(.white)
                .frame(width: 8, height: 8)
                .overlay(Circle().stroke(tint, lineWidth: 2))
                .accessibilityLabel(Text("Bus stop \(stop.name)", comment: "Map pin accessibility label. Do not translate the stop name."))
        }
    }
}

/// "12 · 4m" — route capsule in its colour, time capsule green (or orange when it's here).
struct MapArrivalBadge: View {
    let arrival: MapBusArrival
    let now: Date

    var body: some View {
        let minutes = arrival.date.timeIntervalSince(now) / 60
        HStack(spacing: 2) {
            Text(arrival.route)
                .font(.system(size: 12, weight: .heavy, design: .rounded))
                .foregroundStyle(.white)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(GOBusRouteColor.fill(for: arrival.route), in: Self.half(leading: true))
            Text(MapArrivalText.short(until: arrival.date, now: now))
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundStyle(.white)
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(minutes < 2 ? Color.orange : Color(red: 0.16, green: 0.62, blue: 0.29),
                            in: Self.half(leading: false))
        }
        .lineLimit(1)
        // Annotations propose a narrow width; take the badge's own size so times never truncate.
        .fixedSize()
        .padding(3)
        .background(.regularMaterial, in: Capsule())
        .shadow(color: .black.opacity(0.15), radius: 2, y: 1)
        .accessibilityElement(children: .combine)
    }

    /// Round on the outside, tight where the two halves meet.
    private static func half(leading: Bool) -> UnevenRoundedRectangle {
        let outer: CGFloat = 10, inner: CGFloat = 3
        return UnevenRoundedRectangle(
            topLeadingRadius: leading ? outer : inner, bottomLeadingRadius: leading ? outer : inner,
            bottomTrailingRadius: leading ? inner : outer, topTrailingRadius: leading ? inner : outer,
            style: .continuous)
    }
}

/// Badges stacked above a stop pin. Minutes tick on their own.
struct MapBusStopAnnotation: View {
    let stop: MapBusStop
    var maxBadges = 2

    var body: some View {
        VStack(spacing: 3) {
            if stop.showsBadges {
                TimelineView(.everyMinute) { context in
                    VStack(spacing: 2) {
                        ForEach(Array(stop.arrivals.filter { $0.date > context.date.addingTimeInterval(-60) }
                            .prefix(maxBadges)), id: \.self) { arrival in
                            MapArrivalBadge(arrival: arrival, now: context.date)
                        }
                    }
                }
            }
            MapBusStopPin(stop: stop)
        }
    }
}

/// A white chevron that points along the path, whatever way the map is turned.
struct MapDirectionChevron: View {
    let bearing: Double
    let mapHeading: Double

    var body: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 8, weight: .black))
            .foregroundStyle(.white)
            .rotationEffect(.degrees(bearing - mapHeading - 90))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}
