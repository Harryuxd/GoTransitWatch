//
//  ShellLiveBuses.swift
//  Go Transit-Tracker
//
//  Live GO buses on the persistent map for the bus routes it is showing. Service at
//  a Glance reports each bus about once a minute; `LiveBusMotion` fills the gap so
//  markers keep rolling along the route instead of hopping. The map is only asked
//  to redraw once a second, and MapKit animates each marker linearly over that
//  second, so the motion stays smooth without rebuilding the map every frame.
//

import SwiftUI
import CoreLocation
import Combine

@MainActor
final class LiveBusTracker: ObservableObject {
    struct Marker: Identifiable, Equatable {
        let id: String
        let route: String
        let title: String
        var coordinate: CLLocationCoordinate2D
        /// Unwrapped (may pass 360) so a turn through north doesn't spin the arrow.
        var heading: Double?

        static func == (a: Marker, b: Marker) -> Bool {
            a.id == b.id && a.route == b.route && a.title == b.title && a.heading == b.heading
                && a.coordinate.latitude == b.coordinate.latitude && a.coordinate.longitude == b.coordinate.longitude
        }
    }

    @Published private(set) var markers: [Marker] = []

    private var routes: Set<String> = []
    private var paths: [LiveBusPath] = []
    private var motions: [String: LiveBusMotion] = [:]
    private var info: [String: (route: String, title: String)] = [:]
    private var unwrappedHeadings: [String: Double] = [:]

    /// Seconds between redraws; MapKit animates each marker across it.
    private static let frame: TimeInterval = 1
    /// A bus that hasn't reported for this long is parked or off-line.
    private static let staleAfter: TimeInterval = 10 * 60

    private static let feedDate: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "America/Toronto")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter
    }()

    static func routeKey(_ code: String?) -> String? {
        guard let code = code?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased(), !code.isEmpty else { return nil }
        return code
    }

    /// Follows buses on `routes`, drawn on `segments`, until the task is cancelled.
    func track(routes: Set<String>, segments: [SearchJourneyMap.Segment]) async {
        self.routes = routes
        paths = segments.compactMap { LiveBusPath(id: $0.id, coordinates: $0.coordinates) }
        for id in Array(motions.keys) {
            guard let route = info[id]?.route, routes.contains(route) else { remove(id); continue }
            motions[id]?.updatePaths(paths)
        }
        guard !routes.isEmpty else {
            if !markers.isEmpty { markers = [] }
            return
        }
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await self.pollLoop() }
            group.addTask { await self.frameLoop() }
        }
    }

    private func pollLoop() async {
        while !Task.isCancelled {
            let delay: TimeInterval
            do {
                let response = try await GOTransitService.shared.getActiveBuses()
                guard !Task.isCancelled else { return }
                delay = ingest(response.activeBuses, now: Date())
            } catch {
                delay = 30
            }
            try? await Task.sleep(for: .seconds(delay))
        }
    }

    private func frameLoop() async {
        var last = Date()
        while !Task.isCancelled {
            let now = Date()
            let dt = min(5, now.timeIntervalSince(last))
            last = now
            // Aim one frame ahead: MapKit spends that frame gliding there.
            let ahead = now.addingTimeInterval(Self.frame)
            for id in Array(motions.keys) { motions[id]?.advance(to: ahead, dt: dt) }
            publish(animated: true)
            try? await Task.sleep(for: .seconds(Self.frame))
        }
    }

    /// Applies a feed response; returns seconds until the next fix is likely.
    private func ingest(_ buses: [ActiveBus], now: Date) -> TimeInterval {
        var seen = Set<String>()
        var newest: Date?
        var added = false
        for bus in buses {
            guard let id = Self.routeKey(bus.tripNumber),
                  let route = [bus.routeNumber, bus.lineCode].compactMap(Self.routeKey).first(where: routes.contains),
                  let lat = bus.latitude, let lon = bus.longitude, lat != 0, lon != 0,
                  let stamp = bus.modifiedDate, let time = Self.feedDate.date(from: stamp),
                  now.timeIntervalSince(time) < Self.staleAfter else { continue }
            let coordinate = CLLocationCoordinate2D(latitude: lat, longitude: lon)
            guard CLLocationCoordinate2DIsValid(coordinate) else { continue }
            seen.insert(id)
            newest = max(newest ?? time, time)
            let fix = LiveBusMotion.Fix(coordinate: coordinate, time: time, course: bus.course,
                                        isInMotion: bus.isInMotion ?? true)
            info[id] = (route, bus.display?.trimmingCharacters(in: .whitespaces) ?? route)
            if motions[id] == nil {
                motions[id] = LiveBusMotion(fix: fix, paths: paths)
                added = true
            } else {
                motions[id]?.receive(fix, paths: paths)
            }
        }
        for id in Array(motions.keys) where !seen.contains(id) { remove(id) }
        if added { publish(animated: false) }
        // Buses report on a shared minute; ask again just after the next round lands.
        if let newest {
            let wait = newest.addingTimeInterval(63).timeIntervalSince(now)
            if (5...75).contains(wait) { return wait }
        }
        return 20
    }

    private func remove(_ id: String) {
        motions[id] = nil
        info[id] = nil
        unwrappedHeadings[id] = nil
    }

    private func publish(animated: Bool) {
        let next: [Marker] = motions.keys.sorted().compactMap { id in
            guard let motion = motions[id], let info = info[id] else { return nil }
            return Marker(id: id, route: info.route, title: info.title,
                          coordinate: motion.displayed, heading: unwrap(motion.heading, id: id))
        }
        guard next != markers else { return }
        if animated {
            withAnimation(.linear(duration: Self.frame)) { markers = next }
        } else {
            markers = next
        }
    }

    private func unwrap(_ heading: Double?, id: String) -> Double? {
        guard let heading else { return unwrappedHeadings[id] }
        guard let previous = unwrappedHeadings[id] else {
            unwrappedHeadings[id] = heading
            return heading
        }
        let delta = (heading - previous + 540).truncatingRemainder(dividingBy: 360) - 180
        let value = previous + delta
        unwrappedHeadings[id] = value
        return value
    }
}

/// Route-coloured bus puck with a pointer showing which way it's going.
struct LiveBusMapMarker: View {
    let route: String
    let heading: Double?
    let mapHeading: Double

    var body: some View {
        let color = GOBusRouteColor.fill(for: route)
        ZStack {
            if let heading {
                LiveBusPointer()
                    .fill(color)
                    .frame(width: 10, height: 7)
                    .offset(y: -16)
                    .rotationEffect(.degrees(heading - mapHeading))
            }
            Circle()
                .fill(color)
                .frame(width: 24, height: 24)
                .overlay(Circle().stroke(.white, lineWidth: 2))
                .shadow(color: .black.opacity(0.3), radius: 2, y: 1)
            Image(systemName: "bus.fill")
                .font(.system(size: 11, weight: .bold))
                .foregroundStyle(.white)
        }
        .frame(width: 40, height: 40)
        .accessibilityElement(children: .ignore)
    }
}

private struct LiveBusPointer: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
        path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        path.closeSubpath()
        return path
    }
}
