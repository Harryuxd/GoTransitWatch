//
//  ShellLiveBuses.swift
//  Go Transit-Tracker
//
//  Live GO trains and buses on the persistent map: trains on the lines it draws,
//  buses on the bus routes it is showing (or every bus, from Union's bus board).
//  Service at a Glance reports each vehicle about once a minute; `LiveBusMotion`
//  fills the gap by carrying each one along its track or route at the speed it was
//  last measured doing.
//
//  Markers are drawn in a `Canvas` over the map, one frame at a time, rather than
//  as map annotations: moving an annotation means rebuilding the whole map, so it
//  can only step. Each frame projects the vehicles through the `MapProxy`, so they
//  move continuously at their own speed and stay put on the map while it pans.
//

import SwiftUI
import MapKit
import CoreLocation
import Combine

@MainActor
final class LiveVehicleTracker: ObservableObject {
    enum Kind: Equatable { case train, bus }

    struct Marker {
        let kind: Kind
        let color: Color
        let coordinate: CLLocationCoordinate2D
        let heading: Double?
        let formation: MapTrainFormation?
        let track: (path: LiveBusPath, along: Double)?
    }

    /// Drives the drawing layer's clock; it sleeps while there is nothing to draw.
    @Published private(set) var hasVehicles = false
    /// Camera heading, kept current while the map turns (not published: read per frame).
    var mapHeading: Double = 0

    private struct Info { let kind: Kind; let route: String; let trip: String; let color: Color; var formation: MapTrainFormation? }

    private var busRoutes: Set<String> = []
    private var allBuses = false
    private var allBusesFilter: String?
    private var trainLines: Set<String> = []
    private var busPaths: [LiveBusPath] = []
    private var trainPaths: [String: [LiveBusPath]] = [:]
    private var motions: [String: LiveBusMotion] = [:]
    private var info: [String: Info] = [:]
    private var lastFrame: Date?
    /// Every GO bus road shape, so each bus follows its own road (loaded once).
    private var shapeIndex: GOBusShapeIndex?
    private var isLoadingShapes = false
    private var shapePaths: [String: LiveBusPath] = [:]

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

    /// Follows buses on `busRoutes` (snapped to `busSegments`), or every bus when
    /// `allBuses` (optionally one route), and trains on `trainLines` (snapped to the
    /// GO track) until the task is cancelled.
    func track(busRoutes: Set<String>, busSegments: [SearchJourneyMap.Segment],
               allBuses: Bool = false, allBusesFilter: String? = nil,
               trainLines: Set<String>) async {
        self.busRoutes = busRoutes
        self.allBuses = allBuses
        self.allBusesFilter = allBusesFilter
        self.trainLines = trainLines
        busPaths = busSegments.compactMap { LiveBusPath(id: $0.id, coordinates: $0.coordinates) }
        trainPaths = [:]
        for line in trainLines {
            trainPaths[line] = GORailTrackShapes.linePolylines(forLine: line).enumerated().compactMap { index, coords in
                LiveBusPath(id: "\(line)-\(index)", coordinates: coords)
            }
        }
        for id in Array(motions.keys) {
            guard let info = info[id], isTracked(kind: info.kind, route: info.route) else { remove(id); continue }
            motions[id]?.updatePaths(paths(for: info))
        }
        refreshHasVehicles()
        guard allBuses || !busRoutes.isEmpty || !trainLines.isEmpty else { return }
        if wantsBuses { loadShapesIfNeeded() }
        await pollLoop()
    }

    /// Every vehicle where it should be drawn at `date`. Called once per frame.
    func frame(at date: Date) -> [Marker] {
        let dt = lastFrame.map { min(0.25, max(0, date.timeIntervalSince($0))) } ?? 0
        lastFrame = date
        var markers: [Marker] = []
        markers.reserveCapacity(motions.count)
        for id in motions.keys {
            guard let info = info[id] else { continue }
            motions[id]?.advance(to: date, dt: dt)
            guard let motion = motions[id] else { continue }
            markers.append(Marker(kind: info.kind, color: info.color, coordinate: motion.displayed, heading: motion.heading,
                                  formation: info.formation, track: info.formation == nil ? nil : motion.trackPosition))
        }
        // Trains over buses.
        return markers.sorted { $0.kind == .bus && $1.kind == .train }
    }

    private var wantsBuses: Bool { allBuses || !busRoutes.isEmpty }

    private func isTracked(kind: Kind, route: String) -> Bool {
        switch kind {
        case .train: return trainLines.contains(route)
        case .bus: return allBuses ? BusRouteFilterMenu.matches(route, filter: allBusesFilter) : busRoutes.contains(route)
        }
    }

    /// What a vehicle snaps to: a train to its line's track; a bus to its own trip's road
    /// shape, else the route drawn on the map, else every shape of its route.
    private func paths(for info: Info) -> [LiveBusPath] {
        guard info.kind == .bus else { return trainPaths[info.route] ?? [] }
        if let shape = shapeIndex?.tripShape[info.trip], let path = shapePath(shape) { return [path] }
        if !busPaths.isEmpty { return busPaths }
        return (shapeIndex?.routeShapes[info.route] ?? []).compactMap(shapePath)
    }

    private func shapePath(_ id: String) -> LiveBusPath? {
        if let cached = shapePaths[id] { return cached }
        guard let points = shapeIndex?.shapes[id], let path = LiveBusPath(id: "shape-\(id)", coordinates: points) else { return nil }
        shapePaths[id] = path
        return path
    }

    private func loadShapesIfNeeded() {
        guard shapeIndex == nil, !isLoadingShapes else { return }
        isLoadingShapes = true
        Task { [weak self] in
            let index = await GOBusGTFSSchedule.shared.busShapeIndex()
            guard let self else { return }
            self.isLoadingShapes = false
            guard let index else { return }
            self.shapeIndex = index
            // Buses already on the map move onto their roads.
            for (id, info) in self.info where info.kind == .bus {
                self.motions[id]?.updatePaths(self.paths(for: info))
            }
        }
    }

    private func pollLoop() async {
        while !Task.isCancelled {
            let wantsTrains = !trainLines.isEmpty, wantsBuses = wantsBuses
            async let trains = wantsTrains ? try? GOTransitService.shared.getActiveTrains().activeTrains : nil
            async let buses = wantsBuses ? try? GOTransitService.shared.getActiveBuses().activeBuses : nil
            let (trainList, busList) = await (trains, buses)
            guard !Task.isCancelled else { return }
            var reports: [Report] = []
            var answered = Set<Kind>()
            if let trainList {
                answered.insert(.train)
                reports += trainList.map {
                    Report(kind: .train, trip: $0.tripNumber, codes: [$0.lineCode],
                           latitude: $0.latitude, longitude: $0.longitude, course: $0.course,
                           isInMotion: $0.isInMotion, stamp: $0.modifiedDate, cars: $0.cars)
                }
            }
            if let busList {
                answered.insert(.bus)
                reports += busList.map {
                    Report(kind: .bus, trip: $0.tripNumber, codes: [$0.routeNumber, $0.lineCode],
                           latitude: $0.latitude, longitude: $0.longitude, course: $0.course,
                           isInMotion: $0.isInMotion, stamp: $0.modifiedDate)
                }
            }
            let delay = answered.isEmpty ? 30 : ingest(reports, answered: answered, now: Date())
            try? await Task.sleep(for: .seconds(delay))
        }
    }

    /// One vehicle from either feed.
    private struct Report {
        let kind: Kind
        let trip: String?
        let codes: [String?]
        let latitude: Double?
        let longitude: Double?
        let course: Double?
        let isInMotion: Bool?
        let stamp: String?
        var cars: String? = nil
    }

    /// Applies feed responses; returns seconds until the next fix is likely.
    private func ingest(_ reports: [Report], answered: Set<Kind>, now: Date) -> TimeInterval {
        var seen = Set<String>()
        var newest: Date?
        for report in reports {
            let keys = report.codes.compactMap(Self.routeKey)
            let route: String? = report.kind == .bus && allBuses
                ? keys.first.flatMap { isTracked(kind: .bus, route: $0) ? $0 : nil }
                : keys.first { isTracked(kind: report.kind, route: $0) }
            guard let route, let trip = Self.routeKey(report.trip),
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
            if info[id]?.route != route {
                let color = report.kind == .train
                    ? (GOLine.find(code: route)?.displayColor ?? Color("TransitGreen"))
                    : GOBusRouteColor.fill(for: route)
                info[id] = Info(kind: report.kind, route: route, trip: trip, color: color)
            }
            if report.kind == .train {
                info[id]?.formation = MapTrainFormation(count: TrainConsistArt.parseCars(report.cars))
            }
            guard let entry = info[id] else { continue }
            if motions[id] == nil {
                motions[id] = LiveBusMotion(fix: fix, paths: paths(for: entry))
            } else {
                motions[id]?.receive(fix, paths: paths(for: entry))
            }
        }
        // Only drop vehicles from a feed that answered; a failed fetch keeps the last view.
        for id in Array(motions.keys) where !seen.contains(id) {
            if let kind = info[id]?.kind, answered.contains(kind) { remove(id) }
        }
        refreshHasVehicles()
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
    }

    private func refreshHasVehicles() {
        let has = !motions.isEmpty
        if has != hasVehicles { hasVehicles = has }
        if !has { lastFrame = nil }
    }
}

/// Draws the live vehicles over the map every frame (up to 60 fps), pinned to the
/// map through `proxy`. Not interactive: touches go to the map underneath.
struct LiveVehicleLayer: View {
    @ObservedObject var tracker: LiveVehicleTracker
    let proxy: MapProxy

    var body: some View {
        TimelineView(.animation(paused: !tracker.hasVehicles)) { timeline in
            Canvas { context, size in
                let markers = tracker.frame(at: timeline.date)
                let mapHeading = tracker.mapHeading
                let bounds = CGRect(origin: .zero, size: size).insetBy(dx: -70, dy: -70)
                let center = CGPoint(x: size.width / 2, y: size.height / 2)
                let metresPerPoint: Double? = {
                    guard markers.contains(where: { $0.track != nil }),
                          let a = proxy.convert(center, from: .local),
                          let b = proxy.convert(CGPoint(x: center.x + 10, y: center.y), from: .local) else { return nil }
                    return MKMapPoint(a).distance(to: MKMapPoint(b)) / 10
                }()
                let train = context.resolve(Image("GOTrainMapTop").renderingMode(.original))
                var bus = context.resolve(Image(systemName: "bus.fill"))
                bus.shading = .color(.white)
                for marker in markers {
                    guard let point = proxy.convert(marker.coordinate, to: .local), bounds.contains(point) else { continue }
                    let angle = Angle.degrees((marker.heading ?? 0) - mapHeading)
                    var item = context
                    item.translateBy(x: point.x, y: point.y)
                    switch marker.kind {
                    case .train:
                        item.fill(Circle().path(in: CGRect(x: -15, y: -15, width: 30, height: 30)),
                                  with: .color(marker.color.opacity(0.25)))
                        if let formation = marker.formation {
                            item.withCGContext { cg in
                                formation.draw(in: cg, heading: angle.radians, spacing: 11) { offset in
                                    guard let track = marker.track, let scale = metresPerPoint, scale > 0 else { return nil }
                                    let distance = track.along + offset * scale
                                    guard distance >= 0, distance <= track.path.length,
                                          let projected = proxy.convert(track.path.point(at: distance).coordinate, to: .local) else { return nil }
                                    return CGPoint(x: projected.x - point.x, y: projected.y - point.y)
                                }
                            }
                        } else {
                            item.rotate(by: angle)
                            item.draw(train, in: CGRect(x: -9, y: -24, width: 18, height: 48))
                        }
                    case .bus:
                        if marker.heading != nil {
                            var pointer = item
                            pointer.rotate(by: angle)
                            var arrow = Path()
                            arrow.move(to: CGPoint(x: 0, y: -19))
                            arrow.addLine(to: CGPoint(x: 5, y: -12))
                            arrow.addLine(to: CGPoint(x: -5, y: -12))
                            arrow.closeSubpath()
                            pointer.fill(arrow, with: .color(marker.color))
                        }
                        let disc = Circle().path(in: CGRect(x: -12, y: -12, width: 24, height: 24))
                        item.fill(Circle().path(in: CGRect(x: -13, y: -12, width: 26, height: 26)),
                                  with: .color(.black.opacity(0.18)))
                        item.fill(disc, with: .color(marker.color))
                        item.stroke(disc, with: .color(.white), lineWidth: 2)
                        item.draw(bus, in: CGRect(x: -6, y: -6, width: 12, height: 12))
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
