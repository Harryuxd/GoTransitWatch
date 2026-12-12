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
        let id: String
        let kind: Kind
        let color: Color
        let coordinate: CLLocationCoordinate2D
        let heading: Double?
        let busBody: String?
        let formation: MapTrainFormation?
        let track: (path: LiveBusPath, along: Double)?
    }

    /// Drives the drawing layer's clock; it sleeps while there is nothing to draw.
    @Published private(set) var hasVehicles = false
    /// Camera heading, kept current while the map turns (not published: read per frame).
    var mapHeading: Double = 0
    /// Camera tilt in degrees (0 = straight down). Tilted maps show the cars' sides.
    var mapPitch: Double = 0

    private struct Info {
        let kind: Kind; let route: String; let trip: String; let color: Color
        var formation: MapTrainFormation?; var busBody: String?
        var trip_: Trip = .init()
    }

    /// Where a vehicle is going, from the latest feed fix (stop codes).
    struct Trip: Equatable {
        var destination: String?
        var display: String?
        var nextStop: String?
        var atStation: String?
        var delaySeconds: Int?
    }

    /// What the tapped vehicle's card shows.
    struct Detail: Equatable {
        let id: String
        let kind: Kind
        let route: String
        let color: Color
        let trip: Trip
    }

    /// The tapped vehicle, if any; its card stays up until the map is tapped elsewhere.
    @Published private(set) var selectedID: String?
    var selectedDetail: Detail? {
        guard let id = selectedID, let entry = info[id] else { return nil }
        return Detail(id: id, kind: entry.kind, route: entry.route, color: entry.color, trip: entry.trip_)
    }
    /// Where each vehicle was drawn last frame, for tapping (not published: per frame).
    var drawnPoints: [(id: String, kind: Kind, point: CGPoint)] = []

    /// Selects the vehicle drawn nearest a tap (trains first), or clears the selection.
    func select(at point: CGPoint) {
        var best: (id: String, rank: CGFloat)?
        for drawn in drawnPoints {
            let distance: CGFloat = hypot(drawn.point.x - point.x, drawn.point.y - point.y)
            guard distance < 28 else { continue }
            // Trains win over buses on the same spot.
            let rank = distance + (drawn.kind == .train ? 0 : 100)
            if best == nil || rank < best!.rank { best = (drawn.id, rank) }
        }
        let id = best?.id
        if id != selectedID { selectedID = id }
    }

    func clearSelection() { if selectedID != nil { selectedID = nil } }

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
            markers.append(Marker(id: id, kind: info.kind, color: info.color, coordinate: motion.displayed, heading: motion.heading,
                                  busBody: info.busBody, formation: info.formation, track: motion.trackPosition))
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
            async let fleet = wantsBuses ? try? GOTransitService.shared.busFleetIndex() : nil
            let (trainList, busList, fleetIndex) = await (trains, buses, fleet)
            guard !Task.isCancelled else { return }
            var reports: [Report] = []
            var answered = Set<Kind>()
            if let trainList {
                answered.insert(.train)
                reports += trainList.map {
                    Report(kind: .train, trip: $0.tripNumber, codes: [$0.lineCode],
                           latitude: $0.latitude, longitude: $0.longitude, course: $0.course,
                           isInMotion: $0.isInMotion, stamp: $0.modifiedDate, cars: $0.cars,
                           trip_: Trip(destination: $0.destinationCode, display: $0.display,
                                       nextStop: $0.nextStopCode, atStation: $0.atStationCode,
                                       delaySeconds: $0.delaySeconds))
                }
            }
            if let busList {
                answered.insert(.bus)
                reports += busList.map {
                    Report(kind: .bus, trip: $0.tripNumber, codes: [$0.routeNumber, $0.lineCode],
                           latitude: $0.latitude, longitude: $0.longitude, course: $0.course,
                           isInMotion: $0.isInMotion, stamp: $0.modifiedDate,
                           busBody: fleetIndex?.lookup(line: $0.lineCode, trip: $0.tripNumber),
                           trip_: Trip(destination: $0.destinationCode, display: $0.display,
                                       nextStop: $0.nextStopCode, atStation: $0.atStationCode,
                                       delaySeconds: $0.delaySeconds))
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
        var busBody: String? = nil
        var trip_: Trip = .init()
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
            } else {
                info[id]?.busBody = report.busBody
            }
            if info[id]?.trip_ != report.trip_ {
                info[id]?.trip_ = report.trip_
                if id == selectedID { objectWillChange.send() }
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
        if selectedID == id { selectedID = nil }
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
                let tilt = sin(min(max(tracker.mapPitch, 0), 80) * .pi / 180)
                let bounds = CGRect(origin: .zero, size: size).insetBy(dx: -70, dy: -70)
                let train = context.resolve(Image("GOTrainMapTop").renderingMode(.original))
                let doubleDecker = context.resolve(Image("GODoubleDeckerMap").renderingMode(.original))
                let coach = context.resolve(Image("GOCoachMap").renderingMode(.original))
                var generic = context.resolve(Image(systemName: "bus.fill"))
                generic.shading = .color(.white)
                var drawn: [(id: String, kind: LiveVehicleTracker.Kind, point: CGPoint)] = []
                defer { tracker.drawnPoints = drawn }
                for marker in markers {
                    guard let point = proxy.convert(marker.coordinate, to: .local), bounds.contains(point) else { continue }
                    drawn.append((marker.id, marker.kind, point))
                    if marker.id == tracker.selectedID {
                        let ring = Circle().path(in: CGRect(x: point.x - 22, y: point.y - 22, width: 44, height: 44))
                        context.fill(ring, with: .color(marker.color.opacity(0.22)))
                        context.stroke(ring, with: .color(marker.color), lineWidth: 2.5)
                    }
                    var angle = Angle.degrees((marker.heading ?? 0) - mapHeading)
                    // Use the on-screen tangent for rigid markers, even on pitched maps.
                    if marker.formation == nil, let track = marker.track {
                        let a = track.path.point(at: track.along - 3).coordinate
                        let b = track.path.point(at: track.along + 3).coordinate
                        if let start = proxy.convert(a, to: .local), let end = proxy.convert(b, to: .local), start != end {
                            let opposite = cos(((marker.heading ?? 0) - TrainMapHeading.bearing(from: a, to: b)) * .pi / 180) < 0
                            angle = .radians(atan2(end.x - start.x, start.y - end.y) + (opposite ? .pi : 0))
                        }
                    }
                    var item = context
                    item.translateBy(x: point.x, y: point.y)
                    switch marker.kind {
                    case .train:
                        item.fill(Circle().path(in: CGRect(x: -15, y: -15, width: 30, height: 30)),
                                  with: .color(marker.color.opacity(0.25)))
                        if let formation = marker.formation {
                            let rail = marker.track.map { track in
                                ProjectedRail(path: track.path, along: track.along, origin: point) {
                                    proxy.convert($0, to: .local)
                                }
                            }
                            // Marker size far out; true size (a ~26 m car) once zoomed in past it.
                            var spacing: CGFloat = 11
                            if let track = marker.track,
                               let a = proxy.convert(track.path.point(at: track.along - 13).coordinate, to: .local),
                               let b = proxy.convert(track.path.point(at: track.along + 13).coordinate, to: .local) {
                                spacing = min(max(11, hypot(b.x - a.x, b.y - a.y)), 220)
                            }
                            let width = max(8, spacing * 0.14)
                            // A bilevel car is about 1.6× as tall as it is wide.
                            let wall = width * 1.6 * tilt
                            item.withCGContext { cg in
                                formation.draw(in: cg, heading: angle.radians, spacing: spacing,
                                               width: width, wall: wall, project: rail?.point)
                            }
                        } else {
                            item.rotate(by: angle)
                            item.draw(train, in: CGRect(x: -9, y: -24, width: 18, height: 48))
                        }
                    case .bus:
                        let halo = Circle().path(in: CGRect(x: -15, y: -15, width: 30, height: 30))
                        item.fill(halo, with: .color(marker.color.opacity(0.28)))
                        guard marker.busBody == "double" || marker.busBody == "coach" else {
                            item.fill(Circle().path(in: CGRect(x: -12, y: -12, width: 24, height: 24)), with: .color(marker.color))
                            item.draw(generic, in: CGRect(x: -6, y: -6, width: 12, height: 12))
                            continue
                        }
                        let bus = marker.busBody == "coach" ? coach : doubleDecker
                        let busWidth = 48 * bus.size.width / max(1, bus.size.height)
                        if marker.heading != nil { item.rotate(by: angle) }
                        item.addFilter(.shadow(color: .black.opacity(0.45), radius: 1.5, y: 1))
                        item.draw(bus, in: CGRect(x: -busWidth / 2, y: -24, width: busWidth, height: 48))
                    }
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The tapped vehicle: its line, where it's going, its next stop and how late it runs.
struct LiveVehicleCard: View {
    let detail: LiveVehicleTracker.Detail
    let onClose: () -> Void

    private var title: String {
        if detail.kind == .train, let line = GOLine.find(code: detail.route) { return line.name }
        return String(localized: "Route \(detail.route)")
    }

    /// A stop's name, or nil for codes that name no stop (track points such as "CHER").
    private func stopName(_ code: String?) -> String? {
        guard let code = code?.trimmingCharacters(in: .whitespaces), !code.isEmpty else { return nil }
        let name = RouteStopsProvider.name(forStopCode: code)
        return name == code ? nil : name
    }

    private var destination: String? {
        if let name = stopName(detail.trip.destination) { return name }
        // The feed's headsign reads "LE - Durham College Oshawa GO": drop the line code.
        guard var display = detail.trip.display?.trimmingCharacters(in: .whitespaces), !display.isEmpty else { return nil }
        if let dash = display.range(of: " - "), display.distance(from: display.startIndex, to: dash.lowerBound) <= 4 {
            display = String(display[dash.upperBound...])
        }
        return display
    }

    private var stopLine: String? {
        if let name = stopName(detail.trip.atStation) {
            return String(localized: "At \(name)")
        }
        if let name = stopName(detail.trip.nextStop) {
            return String(localized: "Next stop \(name)",
                          comment: "Map card for a live train or bus: the stop it reaches next. %@ is a station or stop name.")
        }
        return nil
    }

    private var delay: (text: String, late: Bool)? {
        guard let seconds = detail.trip.delaySeconds else { return nil }
        let minutes = seconds / 60
        return minutes >= 2 ? (String(localized: "\(minutes) min late"), true) : (String(localized: "On Time"), false)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Group {
                if detail.kind == .train {
                    // The GO mark and line code (e.g. LW) in the line's colour, as on the boards.
                    GOLineBadge(lineCode: detail.route, logoHeight: 15, fontSize: 17, layout: .stacked)
                } else {
                    ShellBusRouteBadge(number: detail.route, numberSize: 15, vertical: true)
                }
            }
            .frame(minWidth: 40)
            VStack(alignment: .leading, spacing: 2) {
                // Wraps rather than truncating: station names run long at large text sizes.
                (Text(title).foregroundStyle(.secondary)
                    + (delay.map { Text("  ") + Text($0.text).foregroundStyle($0.late ? Color.orange : Color("TransitGreen")) } ?? Text("")))
                    .font(.system(size: 13, weight: .semibold))
                if let destination {
                    Text("To \(destination)")
                        .font(.system(size: 17, weight: .bold, design: .rounded))
                }
                if let stopLine {
                    Text(stopLine).font(.system(size: 14, weight: .medium))
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, height: 28)
                    .background(.quaternary, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Text("Close"))
        }
        .padding(14)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
        .accessibilityElement(children: .combine)
    }
}
