//
//  ShellLiveBuses.swift
//  Go Transit-Tracker
//
//  Live GO trains and buses on the persistent map: trains on the lines it draws,
//  buses on the bus routes it is showing. Service at a Glance reports each vehicle
//  about once a minute; `LiveBusMotion` fills the gap so markers keep rolling along
//  the track or route instead of hopping. The map is only asked to redraw once a
//  second, and MapKit animates each marker linearly over that second, so the motion
//  stays smooth without rebuilding the map every frame.
//

import SwiftUI
import CoreLocation
import Combine

@MainActor
final class LiveVehicleTracker: ObservableObject {
    enum Kind: Equatable { case train, bus }

    struct Marker: Identifiable, Equatable {
        let id: String
        let kind: Kind
        /// Bus route number or GO line code.
        let route: String
        let title: String
        var coordinate: CLLocationCoordinate2D
        /// Unwrapped (may pass 360) so a turn through north doesn't spin the arrow.
        var heading: Double?

        static func == (a: Marker, b: Marker) -> Bool {
            a.id == b.id && a.kind == b.kind && a.route == b.route && a.title == b.title && a.heading == b.heading
                && a.coordinate.latitude == b.coordinate.latitude && a.coordinate.longitude == b.coordinate.longitude
        }
    }

    @Published private(set) var markers: [Marker] = []

    private struct Info { let kind: Kind; let route: String; let title: String }

    private var busRoutes: Set<String> = []
    private var trainLines: Set<String> = []
    private var busPaths: [LiveBusPath] = []
    private var trainPaths: [String: [LiveBusPath]] = [:]
    private var motions: [String: LiveBusMotion] = [:]
    private var info: [String: Info] = [:]
    private var unwrappedHeadings: [String: Double] = [:]

    /// Seconds between redraws; MapKit animates each marker across it.
    private static let frame: TimeInterval = 1
    /// A vehicle that hasn't reported for this long is parked or off-line.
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

    /// Follows buses on `busRoutes` (snapped to `busSegments`) and trains on `trainLines`
    /// (snapped to the GO track) until the task is cancelled.
    func track(busRoutes: Set<String>, busSegments: [SearchJourneyMap.Segment], trainLines: Set<String>) async {
        self.busRoutes = busRoutes
        self.trainLines = trainLines
        busPaths = busSegments.compactMap { LiveBusPath(id: $0.id, coordinates: $0.coordinates) }
        trainPaths = [:]
        for line in trainLines {
            trainPaths[line] = GORailTrackShapes.linePolylines(forLine: line).enumerated().compactMap { index, coords in
                LiveBusPath(id: "\(line)-\(index)", coordinates: coords)
            }
        }
        for id in Array(motions.keys) {
            guard let info = info[id], isTracked(info) else { remove(id); continue }
            motions[id]?.updatePaths(paths(for: info))
        }
        guard !busRoutes.isEmpty || !trainLines.isEmpty else {
            if !markers.isEmpty { markers = [] }
            return
        }
        publish(animated: false)
        await withTaskGroup(of: Void.self) { group in
            group.addTask { await self.pollLoop() }
            group.addTask { await self.frameLoop() }
        }
    }

    private func isTracked(_ info: Info) -> Bool {
        info.kind == .bus ? busRoutes.contains(info.route) : trainLines.contains(info.route)
    }

    private func paths(for info: Info) -> [LiveBusPath] {
        info.kind == .bus ? busPaths : (trainPaths[info.route] ?? [])
    }

    private func pollLoop() async {
        while !Task.isCancelled {
            let wantsTrains = !trainLines.isEmpty, wantsBuses = !busRoutes.isEmpty
            async let trains = wantsTrains ? try? GOTransitService.shared.getActiveTrains().activeTrains : nil
            async let buses = wantsBuses ? try? GOTransitService.shared.getActiveBuses().activeBuses : nil
            let (trainList, busList) = await (trains, buses)
            guard !Task.isCancelled else { return }
            var reports: [Report] = []
            var answered = Set<Kind>()
            if let trainList {
                answered.insert(.train)
                reports += trainList.map {
                    Report(kind: .train, trip: $0.tripNumber, codes: [$0.lineCode], title: $0.display,
                           latitude: $0.latitude, longitude: $0.longitude, course: $0.course,
                           isInMotion: $0.isInMotion, stamp: $0.modifiedDate)
                }
            }
            if let busList {
                answered.insert(.bus)
                reports += busList.map {
                    Report(kind: .bus, trip: $0.tripNumber, codes: [$0.routeNumber, $0.lineCode], title: $0.display,
                           latitude: $0.latitude, longitude: $0.longitude, course: $0.course,
                           isInMotion: $0.isInMotion, stamp: $0.modifiedDate)
                }
            }
            let delay = answered.isEmpty ? 30 : ingest(reports, answered: answered, now: Date())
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

    /// One vehicle from either feed.
    private struct Report {
        let kind: Kind
        let trip: String?
        let codes: [String?]
        let title: String?
        let latitude: Double?
        let longitude: Double?
        let course: Double?
        let isInMotion: Bool?
        let stamp: String?
    }

    /// Applies feed responses; returns seconds until the next fix is likely.
    private func ingest(_ reports: [Report], answered: Set<Kind>, now: Date) -> TimeInterval {
        var seen = Set<String>()
        var newest: Date?
        var added = false
        for report in reports {
            let wanted = report.kind == .bus ? busRoutes : trainLines
            guard let trip = Self.routeKey(report.trip),
                  let route = report.codes.compactMap(Self.routeKey).first(where: wanted.contains),
                  let lat = report.latitude, let lon = report.longitude, lat != 0, lon != 0,
                  let stamp = report.stamp, let time = Self.feedDate.date(from: stamp),
                  now.timeIntervalSince(time) < Self.staleAfter else { continue }
            let coordinate = CLLocationCoordinate2D(latitude: lat, longitude: lon)
            guard CLLocationCoordinate2DIsValid(coordinate) else { continue }
            // Train and bus trip numbers can collide.
            let id = (report.kind == .train ? "T" : "B") + trip
            seen.insert(id)
            newest = max(newest ?? time, time)
            let fix = LiveBusMotion.Fix(coordinate: coordinate, time: time, course: report.course,
                                        isInMotion: report.isInMotion ?? true)
            let entry = Info(kind: report.kind, route: route,
                             title: report.title?.trimmingCharacters(in: .whitespaces) ?? route)
            info[id] = entry
            if motions[id] == nil {
                motions[id] = LiveBusMotion(fix: fix, paths: paths(for: entry))
                added = true
            } else {
                motions[id]?.receive(fix, paths: paths(for: entry))
            }
        }
        // Only drop vehicles from a feed that answered; a failed fetch keeps the last view.
        for id in Array(motions.keys) where !seen.contains(id) {
            if let kind = info[id]?.kind, answered.contains(kind) { remove(id) }
        }
        if added { publish(animated: false) }
        // Vehicles report on a shared minute; ask again just after the next round lands.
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
            return Marker(id: id, kind: info.kind, route: info.route, title: info.title,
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

/// Top-down GO train (the trip map's avatar) in a line-coloured halo, pointing along the track.
struct LiveTrainMapMarker: View {
    let lineCode: String
    let heading: Double?
    let mapHeading: Double

    var body: some View {
        let color = GOLine.find(code: lineCode)?.displayColor ?? Color("TransitGreen")
        ZStack {
            Circle().fill(color.opacity(0.22)).frame(width: 30, height: 30)
            Image("GOTrainMapTop")
                .renderingMode(.original)
                .resizable()
                .scaledToFit()
                .frame(width: 18, height: 48)
                .rotationEffect(.degrees((heading ?? 0) - mapHeading))
        }
        .frame(width: 48, height: 48)
        .shadow(color: .black.opacity(0.22), radius: 3, y: 1)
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
