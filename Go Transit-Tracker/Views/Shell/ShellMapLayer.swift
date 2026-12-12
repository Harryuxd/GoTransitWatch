//
//  ShellMapLayer.swift
//  Go Transit-Tracker
//
//  The single persistent GO network map that lives behind the V2 shell sheet on
//  every tab. Extracted from `MapView` (line overlays, station markers, user
//  puck, network-fit camera) so the map is instantiated once and never rebuilt
//  when the sheet content swaps between tabs.
//
//  Phase 1: station taps report back via `onSelectStation` (the shell decides
//  what to do — for now it can noop). Recenter + network-fit are driven by the
//  shared `ShellMapController`.
//

import SwiftUI
import MapKit
import CoreLocation
import Combine
import PostHog

/// Which GO lines the persistent map draws.
enum ShellMapLineMode: Hashable {
    /// Only the lines used by the rider's My Trips list.
    case myTrains
    /// The whole GO network.
    case all
    /// A rider-picked subset (`customLineCodes`).
    case custom
}

/// Base map layer the persistent map renders (rider-switchable via the floating
/// map-layer menu).
enum ShellMapStyleMode: String, CaseIterable, Hashable, Identifiable {
    /// Apple Maps–style: labels, businesses, and landmarks (POIs visible).
    case explore
    /// GO-focused: muted base map without POI clutter (lines + stations stay on top).
    case standard
    case hybrid
    case satellite

    var id: String { rawValue }

    var title: String {
        switch self {
        case .explore: return String(localized: "Explore")
        case .standard: return String(localized: "Transit")
        case .hybrid: return String(localized: "Hybrid")
        case .satellite: return String(localized: "Satellite")
        }
    }

    var symbolName: String {
        switch self {
        case .explore: return "binoculars.fill"
        case .standard: return "tram.fill"
        case .hybrid: return "map.fill"
        case .satellite: return "globe.americas.fill"
        }
    }
}

@MainActor
final class ShellMapController: ObservableObject {
    /// Bump to recenter on the user's location.
    @Published var recenterTrigger = 0
    /// Bump to fit the whole GO network in view.
    @Published var fitNetworkTrigger = 0
    /// When true the sheet is minimized (Map tab) so the map takes focus.
    @Published var isMapForward = false
    /// Points of the map hidden behind the bottom sheet (0 when there is none, e.g.
    /// side-panel layouts). Centring keeps the target in the strip above it.
    @Published var sheetCoverHeight: CGFloat = 0
    /// Set by the tab that can show a stop's departures (Buses); nil leaves pins untappable.
    @Published var onBusStopTap: ((MapBusStop) -> Void)?
    /// Base map layer (standard / hybrid / satellite) chosen from the map-layer menu.
    @Published var mapStyleMode: ShellMapStyleMode = .explore

    /// Coordinates of the currently focused My Trips trip path (highlighted on
    /// the persistent map). Empty = show the plain network.
    @Published private(set) var focusPath: [CLLocationCoordinate2D] = []
    /// GO line color for the focused trip highlight (official `route_color`).
    @Published private(set) var focusPathLineCode: String?
    /// nil uses the legacy corridor; an empty array shows endpoint pins while geometry loads.
    @Published private(set) var focusSegments: [SearchJourneyMap.Segment]?
    /// User-friendly label for start and end pins on the persistent map
    @Published private(set) var focusStartLabel: String?
    @Published private(set) var focusEndLabel: String?
    /// Bumped whenever the focus path changes so the layer re-fits the camera.
    @Published private(set) var focusFitTrigger = 0

    // MARK: Line visibility
    /// Default: follow the rider's My Trips lines only (not the whole network).
    @Published var lineMode: ShellMapLineMode = .myTrains
    /// Line codes chosen in `.custom` mode.
    @Published var customLineCodes: Set<String> = []
    /// Line codes used by the rider's My Trips list (pushed from the shell root).
    @Published var myTrainsLineCodes: Set<String> = []

    private var allLineCodes: Set<String> { Set(GOLine.all.map(\.code)) }

    /// The line codes the map should currently draw.
    var visibleLineCodes: Set<String> {
        guard !showsAllBuses else { return [] }
        switch lineMode {
        case .myTrains:
            // Fall back to the whole network if the rider has no trips yet.
            return myTrainsLineCodes.isEmpty ? allLineCodes : myTrainsLineCodes
        case .all:
            return allLineCodes
        case .custom:
            return customLineCodes
        }
    }

    /// Union's Buses board is showing: draw every live GO bus. `allBusesFilter` keeps
    /// one route (the board's route filter); nil shows them all.
    @Published var showsAllBuses = false
    @Published var allBusesFilter: String?

    /// Train lines the focused corridor or journey rides. Live trains follow these
    /// too, so a corridor that draws no lines ("All lines", a search journey) still
    /// shows the trains on it.
    @Published private(set) var focusTrainLines: Set<String> = []

    /// Union is the hub every line runs into: frame downtown and the inner ends of
    /// the corridors rather than the whole network out to Niagara and Barrie.
    func focusUnion() {
        let union = CLLocationCoordinate2D(latitude: 43.6453, longitude: -79.3806)
        fit([
            // Centred on Union; the fit lifts it into the map above the sheet.
            CLLocationCoordinate2D(latitude: union.latitude + 0.035, longitude: union.longitude - 0.09),
            CLLocationCoordinate2D(latitude: union.latitude - 0.035, longitude: union.longitude + 0.09),
        ])
    }

    func recenterOnUser() { recenterTrigger &+= 1 }
    func fitNetwork() { fitNetworkTrigger &+= 1 }

    /// Center map camera on a specific coordinate
    @Published var targetCoordinate: CLLocationCoordinate2D?
    @Published var targetCoordinateLabel: String?
    @Published var targetCoordinateTrigger = 0

    func center(on coordinate: CLLocationCoordinate2D, label: String? = nil) {
        guard coordinate.latitude.isFinite, coordinate.longitude.isFinite, CLLocationCoordinate2DIsValid(coordinate) else { return }
        targetCoordinate = coordinate
        targetCoordinateLabel = label
        targetCoordinateTrigger &+= 1
    }

    /// Flips a single line, switching into `.custom` mode seeded from the current
    /// visible set so toggles feel continuous.
    func toggleLine(_ code: String) {
        if lineMode != .custom {
            customLineCodes = visibleLineCodes
            lineMode = .custom
        }
        if customLineCodes.contains(code) {
            customLineCodes.remove(code)
        } else {
            customLineCodes.insert(code)
        }
    }

    /// A selected corridor uses the same ordered stations as the departure board.
    static func corridorStations(from: GOStation, to: GOStation, stations: [GOStation]) -> [GOStation] {
        guard let start = stations.firstIndex(where: { $0.stopCode == from.stopCode }),
              let end = stations.firstIndex(where: { $0.stopCode == to.stopCode }) else { return [from, to] }
        let segment = Array(stations[min(start, end)...max(start, end)])
        return start <= end ? segment : Array(segment.reversed())
    }

    func showCorridor(from: GOStation, to: GOStation, lineCode: String?, stations: [GOStation]) {
        lineMode = .custom
        customLineCodes = lineCode.map { [$0] } ?? []
        let corridor = Self.corridorStations(from: from, to: to, stations: stations)
        let stationCoords = corridor.filter(\.hasCoordinates).map {
            CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude)
        }
        let coordinates = GORailTrackShapes.corridorCoordinates(
            lineCode: lineCode,
            fromCode: from.stopCode,
            toCode: to.stopCode,
            fallback: stationCoords
        )
        setFocusPath(coordinates, lineCode: lineCode,
                     startLabel: from.routeHeadlineName, endLabel: to.routeHeadlineName)
        // "All lines": every train line that serves both ends.
        let trainLines = lineCode.map { [$0] } ?? Set(from.lines).intersection(to.lines)
        if focusTrainLines != trainLines { focusTrainLines = trainLines }
    }

    func showSearchJourney(legs: [GoViewModel.JourneyLeg], from: GOStation, to: GOStation,
                           busPaths: [String: [CLLocationCoordinate2D]] = [:],
                           access: SearchJourneyMap.Segment? = nil, egress: SearchJourneyMap.Segment? = nil,
                           startLabel: String? = nil, endLabel: String? = nil) {
        lineMode = .custom
        customLineCodes = []
        targetCoordinate = nil
        targetCoordinateLabel = nil
        // Draw what is known: one leg without a shape must not hide the others.
        let journey = SearchJourneyMap.segments(legs: legs, busPaths: busPaths)
        let segments = [access].compactMap { $0 } + journey + [egress].compactMap { $0 }
        let stations = [from, to].filter(\.hasCoordinates).map {
            CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude)
        }
        var coordinates = segments.flatMap(\.coordinates)
        if journey.isEmpty {
            coordinates = (access?.coordinates ?? []) + stations + (egress?.coordinates ?? [])
        }
        setFocusPath(coordinates, lineCode: legs.last?.lineCode,
                     startLabel: access == nil ? from.routeHeadlineName : (startLabel ?? from.routeHeadlineName),
                     endLabel: egress == nil ? to.routeHeadlineName : (endLabel ?? to.routeHeadlineName))
        focusSegments = segments
        let trainLines = Set(legs.compactMap(\.lineCode).filter { GOLine.find(code: $0) != nil })
        if focusTrainLines != trainLines { focusTrainLines = trainLines }
        busStops = MapBusStop.stops(fromLegs: legs)
        focusWaypoints = [
            access.flatMap { $0.coordinates.last }.map { .init(id: "board", name: from.routeHeadlineName, coordinate: $0) },
            egress.flatMap { $0.coordinates.first }.map { .init(id: "alight", name: to.routeHeadlineName, coordinate: $0) },
        ].compactMap { $0 }
    }

    func showBusRoute(_ lineCode: String, segments: [SearchJourneyMap.Segment], stops: [MapBusStop] = []) {
        lineMode = .custom
        customLineCodes = []
        targetCoordinate = nil
        targetCoordinateLabel = nil
        setFocusPath(segments.flatMap(\.coordinates), lineCode: lineCode)
        focusSegments = segments
        busStops = stops
    }

    /// Stops along the focused path (a picked route, or a trip's bus legs).
    /// Cleared with the path.
    @Published private(set) var busStops: [MapBusStop] = []
    /// Stops around the rider, with their next buses. Owned by the Buses tab.
    @Published private(set) var nearbyBusStops: [MapBusStop] = []

    func setBusStops(_ stops: [MapBusStop]) {
        guard stops != busStops else { return }
        busStops = stops
    }

    func setNearbyBusStops(_ stops: [MapBusStop]) {
        guard stops != nearbyBusStops else { return }
        let firstShown = nearbyBusStops.isEmpty && !stops.isEmpty
        nearbyBusStops = stops
        // Bring them into view when they first appear; later refreshes leave the camera alone.
        if firstShown { fit(stops.map(\.coordinate)) }
    }

    /// Where a walk or ride meets GO.
    struct Waypoint: Identifiable {
        let id: String
        let name: String
        let coordinate: CLLocationCoordinate2D
    }

    @Published private(set) var focusWaypoints: [Waypoint] = []
    /// One-shot: zoom to part of the path.
    @Published private(set) var fitCoordinates: [CLLocationCoordinate2D] = []
    @Published private(set) var fitCoordinatesTrigger = 0

    func fit(_ coordinates: [CLLocationCoordinate2D]) {
        fitCoordinates = coordinates
        fitCoordinatesTrigger &+= 1
    }

    /// The rider's dot is allowed on the map.
    @Published var showsRider = false
    /// The map gives away where the rider is, or a place they chose: their dot, or a walk
    /// or ride drawn from it. Replays hide it (`ShellRiderMapReplayMask`).
    var hidesInReplay: Bool { showsRider || !focusWaypoints.isEmpty || !nearbyBusStops.isEmpty }
    /// Sets the highlighted My Trips / corridor path; no-op if unchanged.
    func setFocusPath(_ coords: [CLLocationCoordinate2D], lineCode: String? = nil, startLabel: String? = nil, endLabel: String? = nil) {
        focusSegments = nil
        focusWaypoints = []
        busStops = []
        let trainLines: Set<String> = lineCode.flatMap { GOLine.find(code: $0) == nil ? nil : [$0] } ?? []
        if focusTrainLines != trainLines { focusTrainLines = trainLines }
        let validCoords = coords.filter {
            $0.latitude.isFinite && $0.longitude.isFinite && CLLocationCoordinate2DIsValid($0)
        }
        let pathChanged = Self.signature(validCoords) != Self.signature(focusPath)
        let lineChanged = focusPathLineCode != lineCode
        let labelsChanged = focusStartLabel != startLabel || focusEndLabel != endLabel
        guard pathChanged || lineChanged || labelsChanged else { return }
        focusPath = validCoords
        focusPathLineCode = lineCode
        focusStartLabel = startLabel
        focusEndLabel = endLabel
        if (pathChanged || labelsChanged) && !validCoords.isEmpty { focusFitTrigger &+= 1 }
    }

    private static func signature(_ coords: [CLLocationCoordinate2D]) -> String {
        coords.map { String(format: "%.4f,%.4f", $0.latitude, $0.longitude) }.joined(separator: "|")
    }
}

struct ShellMapLayer: View {
    @ObservedObject var controller: ShellMapController
    @ObservedObject private var stationCatalog = StationCatalog.shared
    @StateObject private var location = LocationManager()
    @StateObject private var liveVehicles = LiveVehicleTracker()
    @Environment(\.scenePhase) private var scenePhase

    var onSelectStation: (MapStationPoint) -> Void = { _ in }

    @State private var cameraPosition: MapCameraPosition = .automatic
    /// Camera heading, so direction chevrons keep pointing along the path.
    @State private var mapHeading: Double = 0
    /// Rough height of the visible map in metres; sets the chevron spacing.
    @State private var visibleMeters: Double = 40_000
    @State private var hasSetInitialRegion = false
    /// The map's full size (it runs under the status bar and the sheet).
    @State private var mapSize: CGSize = .zero
    /// North–south metres the map shows; badges thin out by it.
    @State private var spanMeters: Double = 40_000
    @State private var shouldRecenterOnUser = false
    @State private var isCentredOnUser = false
    @Environment(\.shellUsesWideLayout) private var usesWideLayout
    /// Observed, so the rider's dot is gone before a replay can capture it.
    @AppStorage(AppAnalytics.consentKey) private var sharesAnalytics = true

    private static let userLocationFill = Color("MapLocationGreen")
    /// Extra top inset so the native map compass clears the status bar / notch.
    private static let compassTopInset: CGFloat = 50
    private static let liveVehicleSpace = "liveVehicleMap"
    private var hasFocusPath: Bool { !controller.showsAllBuses && controller.focusPath.count >= 2 }

    private var focusPathColor: Color {
        if controller.focusPathLineCode == UPExpressBrand.routeID { return Color(hex: UPExpressBrand.colorHex) }
        if let code = controller.focusPathLineCode,
           let line = GOLine.find(code: code) {
            return line.displayColor
        }
        if let code = controller.focusPathLineCode, code.first?.isNumber == true {
            return GOBusRouteColor.fill(for: code)
        }
        return (GOLine.find(code: "LW")?.displayColor ?? Color("TransitGreen"))
    }

    /// The MapKit style for the rider's chosen layer. Standard keeps the muted,
    /// POI-free network look; hybrid / satellite show imagery under the overlays.
    private var mapStyle: MapStyle {
        switch controller.mapStyleMode {
        case .explore:
            // Default MapKit POI + label treatment (Apple Maps “Explore”).
            return .standard(elevation: .realistic, emphasis: .automatic, showsTraffic: false)
        case .standard:
            return .standard(elevation: .realistic, emphasis: .muted, pointsOfInterest: .excludingAll, showsTraffic: false)
        case .hybrid:
            return .hybrid(elevation: .realistic, pointsOfInterest: .excludingAll, showsTraffic: false)
        case .satellite:
            return .imagery(elevation: .realistic)
        }
    }

    private func focusEndpoint(fill: Color, label: String? = nil) -> some View {
        VStack(spacing: 3) {
            Circle()
                .fill(fill)
                .frame(width: 14, height: 14)
                .overlay(Circle().stroke(.white, lineWidth: 3))
                .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
            if let label, !label.isEmpty {
                Text(label)
                    .font(.system(size: 11, weight: .bold, design: .rounded))
                    .foregroundColor(.primary)
                    .lineLimit(1)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2.5)
                    .background(.ultraThinMaterial, in: Capsule())
                    .overlay(Capsule().stroke(Color.primary.opacity(0.12), lineWidth: 0.5))
                    .shadow(color: .black.opacity(0.2), radius: 3, y: 1)
            }
        }
    }

    private var visibleLineCodes: Set<String> { controller.visibleLineCodes }

    /// Spots that already carry a labelled endpoint pin; station pins there are skipped
    /// so the full-name label and the station-code chip don't stack on top of each other.
    private var labelledFocusCoordinates: [CLLocationCoordinate2D] {
        if hasFocusPath {
            return [controller.focusPath.first, controller.focusPath.last].compactMap { $0 }
        }
        return controller.targetCoordinate.map { [$0] } ?? []
    }

    private static func isNear(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Bool {
        // ~50 m — a station pin and an endpoint resolved from the same stop.
        abs(a.latitude - b.latitude) < 0.0005 && abs(a.longitude - b.longitude) < 0.0005
    }

    private func station(near coordinate: CLLocationCoordinate2D) -> MapStationPoint? {
        stationPoints.first { Self.isNear($0.coordinate, coordinate) }
    }

    /// Endpoint pin that still opens the station it replaced.
    @ViewBuilder
    private func tappableFocusEndpoint(at coordinate: CLLocationCoordinate2D, fill: Color, label: String?) -> some View {
        if let station = station(near: coordinate) {
            Button { onSelectStation(station) } label: { focusEndpoint(fill: fill, label: label) }
                .buttonStyle(.plain)
        } else {
            focusEndpoint(fill: fill, label: label)
        }
    }

    private var stationPoints: [MapStationPoint] {
        let visible = visibleLineCodes
        return stationCatalog.stations.compactMap { station in
            // Only stations served by a currently visible line (keeps the map
            // focused on My Trips content instead of every rail).
            guard station.lines.contains(where: { visible.contains($0) }) else { return nil }
            return MapStationPoint(
                id: station.stopCode,
                stopCode: station.stopCode,
                title: station.displayName,
                coordinate: CLLocationCoordinate2D(latitude: station.latitude, longitude: station.longitude),
                servedLines: station.lines
            )
        }
    }

    private var lineOverlays: [MapLineOverlay] {
        let visible = visibleLineCodes
        return GOLine.all.flatMap { line -> [MapLineOverlay] in
            guard visible.contains(line.code) else { return [] }
            let polylines = GORailTrackShapes.linePolylines(forLine: line.code)
            return polylines.enumerated().compactMap { index, coords in
                guard coords.count > 1 else { return nil }
                return MapLineOverlay(
                    id: index == 0 ? line.code : "\(line.code)-\(index)",
                    lineCode: line.code,
                    color: line.displayColor,
                    coordinates: coords
                )
            }
        }
    }

    private static func segmentColor(_ code: String?) -> Color {
        if let line = GOLine.find(code: code) { return line.displayColor }
        return GOBusRouteColor.fill(for: code ?? "GO")
    }

    /// GO lines and bus routes on the map, with the bus shapes their buses are snapped to.
    private var liveVehicleRequest: (key: String, busRoutes: Set<String>, busSegments: [SearchJourneyMap.Segment],
                                     allBuses: Bool, trainLines: Set<String>) {
        guard scenePhase == .active else { return ("off", [], [], false, []) }
        // Union's bus board: every GO bus (or its one filtered route), no trains.
        if controller.showsAllBuses {
            return ("all-buses|" + (controller.allBusesFilter ?? ""), [], [], true, [])
        }
        let trainLines = Set(visibleLineCodes.union(controller.focusTrainLines).compactMap(LiveVehicleTracker.routeKey))
        let segments: [SearchJourneyMap.Segment]
        if !hasFocusPath {
            segments = []
        } else if let focusSegments = controller.focusSegments {
            segments = focusSegments.filter { !$0.walking && !$0.riding && $0.lineCode?.first?.isNumber == true }
        } else if isBusFocusPath {
            segments = [.init(id: "focus", coordinates: controller.focusPath, lineCode: controller.focusPathLineCode)]
        } else {
            segments = []
        }
        let routes = Set(segments.compactMap { LiveVehicleTracker.routeKey($0.lineCode) })
        let key = trainLines.sorted().joined(separator: ",") + "|" + routes.sorted().joined(separator: ",") + "|"
            + segments.map { "\($0.id):\($0.coordinates.count)" }.joined(separator: ",")
        return (key, routes, segments, false, trainLines)
    }

    private var isBusFocusPath: Bool {
        guard let code = controller.focusPathLineCode else { return false }
        return code.first?.isNumber == true
    }

    /// Chevrons along the focused rides (trains and buses), about eight per screen.
    /// Walks and lifts have no direction worth showing.
    private var directionArrows: [MapPathArrows.Arrow] {
        guard hasFocusPath else { return [] }
        let spacing = max(150, visibleMeters / 8)
        if let segments = controller.focusSegments {
            return segments.filter { !$0.walking && !$0.riding }.flatMap {
                MapPathArrows.arrows(along: $0.coordinates, spacing: spacing, limit: 30, idPrefix: $0.id)
            }
        }
        return MapPathArrows.arrows(along: controller.focusPath, spacing: spacing, limit: 40, idPrefix: "focus")
    }

    /// Route dots first so pins and badges draw over them.
    private var drawnBusStops: [MapBusStop] {
        let focused = hasFocusPath ? controller.busStops : []
        let nearbyIDs = Set(controller.nearbyBusStops.map { $0.coordinate.latitude * 1e6 + $0.coordinate.longitude })
        let route = focused.filter { !nearbyIDs.contains($0.coordinate.latitude * 1e6 + $0.coordinate.longitude) }
        let shown = Self.thinningBadges(controller.nearbyBusStops + route.filter(\.isProminent),
                                        metersPerPoint: mapSize.height > 0 ? spanMeters / mapSize.height : 0)
        let nearbyCount = controller.nearbyBusStops.count
        return route.filter { !$0.isProminent } + shown.dropFirst(nearbyCount) + shown.prefix(nearbyCount)
    }

    /// Hides badges that would sit on top of badges already kept, in priority order,
    /// so a long route zoomed out shows a few readable badges instead of a pile.
    /// The stop's pin stays; only its badges go.
    static func thinningBadges(_ stops: [MapBusStop], metersPerPoint: Double) -> [MapBusStop] {
        guard metersPerPoint > 0 else { return stops }
        let badgeWidth: Double = 130, badgeHeight: Double = 30, pinHeight: Double = 26
        var kept: [CGRect] = []
        return stops.map { stop in
            guard stop.showsBadges else { return stop }
            let count = Double(min(stop.arrivals.count, 2))
            let height = badgeHeight * count + pinHeight
            let metersPerDegree = 111_000.0
            let x = stop.coordinate.longitude * metersPerDegree * cos(stop.coordinate.latitude * .pi / 180) / metersPerPoint
            let y = -stop.coordinate.latitude * metersPerDegree / metersPerPoint
            // Anchored at the bottom, so the badges stack above the stop.
            let rect = CGRect(x: x - badgeWidth / 2, y: y - height, width: badgeWidth, height: height)
            if kept.contains(where: { $0.intersects(rect) }) {
                var hidden = stop
                hidden.badgesHidden = true
                return hidden
            }
            kept.append(rect)
            return stop
        }
    }

    var body: some View {
        MapReader { proxy in
        Map(position: $cameraPosition, interactionModes: .all) {
            ForEach(lineOverlays) { line in
                MapPolyline(coordinates: line.coordinates)
                    .stroke(
                        line.color.opacity(hasFocusPath ? 0.28 : 1),
                        style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round)
                    )
            }

            // Highlighted My Trips path — white casing + official GO line color.
            if hasFocusPath && controller.focusPath.count >= 2 {
                if let segments = controller.focusSegments {
                    ForEach(segments) { segment in
                        if segment.walking || segment.riding {
                            // Thin: black on a light map, white on a dark one.
                            MapPolyline(coordinates: segment.coordinates)
                                .stroke(Color(uiColor: .label),
                                        style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round,
                                                           dash: segment.walking ? [0.5, 5] : [5, 5]))
                        } else {
                            MapPolyline(coordinates: segment.coordinates)
                                .stroke(.white, style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))
                            MapPolyline(coordinates: segment.coordinates)
                                .stroke(Self.segmentColor(segment.lineCode),
                                        style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                        }
                    }
                } else {
                    MapPolyline(coordinates: controller.focusPath)
                        .stroke(.white, style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))
                    MapPolyline(coordinates: controller.focusPath)
                        .stroke(focusPathColor, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))
                }

                if controller.focusSegments == nil && isBusFocusPath && controller.focusPath.count > 2
                    && controller.busStops.isEmpty {
                    ForEach(Array(controller.focusPath.dropFirst().dropLast().enumerated()), id: \.offset) { _, coord in
                        Annotation("", coordinate: coord) {
                            Circle()
                                .fill(.white)
                                .frame(width: 6, height: 6)
                                .overlay(Circle().stroke(focusPathColor, lineWidth: 1.5))
                        }
                    }
                }

                ForEach(directionArrows) { arrow in
                    Annotation("", coordinate: arrow.coordinate) {
                        MapDirectionChevron(bearing: arrow.bearing, mapHeading: mapHeading)
                    }
                    .annotationTitles(.hidden)
                }

                ForEach(controller.focusWaypoints) { waypoint in
                    Annotation(waypoint.name, coordinate: waypoint.coordinate) {
                        tappableFocusEndpoint(at: waypoint.coordinate, fill: focusPathColor, label: waypoint.name)
                    }
                    .annotationTitles(.hidden)
                }

                if let start = controller.focusPath.first, start.latitude.isFinite, start.longitude.isFinite, CLLocationCoordinate2DIsValid(start) {
                    Annotation(controller.focusStartLabel ?? "Origin", coordinate: start) {
                        tappableFocusEndpoint(at: start, fill: Self.userLocationFill, label: controller.focusStartLabel)
                    }
                    .annotationTitles(.hidden)
                }
                if let end = controller.focusPath.last, end.latitude.isFinite, end.longitude.isFinite, CLLocationCoordinate2DIsValid(end) {
                    Annotation(controller.focusEndLabel ?? "Destination", coordinate: end) {
                        tappableFocusEndpoint(at: end, fill: focusPathColor, label: controller.focusEndLabel)
                    }
                    .annotationTitles(.hidden)
                }
            } else if !controller.showsAllBuses, let target = controller.targetCoordinate, target.latitude.isFinite, target.longitude.isFinite, CLLocationCoordinate2DIsValid(target) {
                Annotation(controller.targetCoordinateLabel ?? "Selected", coordinate: target) {
                    tappableFocusEndpoint(at: target, fill: focusPathColor, label: controller.targetCoordinateLabel)
                }
                .annotationTitles(.hidden)
            }

            ForEach(drawnBusStops) { stop in
                Annotation(stop.name, coordinate: stop.coordinate, anchor: stop.showsBadges ? .bottom : .center) {
                    if let onTap = controller.onBusStopTap, stop.stopCode != nil {
                        Button {
                            ShellHaptics.selection()
                            onTap(stop)
                        } label: {
                            MapBusStopAnnotation(stop: stop)
                                // Route dots are 8 pt; give fingers a fair target.
                                .frame(minWidth: 30, minHeight: 30, alignment: .bottom)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityHint(Text("Shows this stop's departures", comment: "Map bus stop pin accessibility hint."))
                    } else {
                        MapBusStopAnnotation(stop: stop)
                    }
                }
                .annotationTitles(.hidden)
            }

            let focused = labelledFocusCoordinates
            ForEach(stationPoints.filter { point in !focused.contains { Self.isNear($0, point.coordinate) } }) { station in
                Annotation(station.title, coordinate: station.coordinate) {
                    Button {
                        onSelectStation(station)
                    } label: {
                        VStack(spacing: 3) {
                            Circle()
                                .fill(station.markerColor)
                                .frame(width: station.stopCode == "UN" ? 14 : 10, height: station.stopCode == "UN" ? 14 : 10)
                                .overlay(
                                    Circle().stroke(.white, lineWidth: station.stopCode == "UN" ? 2.5 : 2)
                                )
                            Text(station.stopCode)
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundColor(.primary)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 2)
                                .background(.thinMaterial, in: Capsule())
                        }
                    }
                    .buttonStyle(.plain)
                }
                .annotationTitles(.hidden)
            }

            // Only once the mask that hides it from replays is up.
            if !sharesAnalytics || controller.showsRider {
                UserAnnotation()
            }
        }
        .mapStyle(mapStyle)
        .onMapCameraChange(frequency: .onEnd) { context in
            mapHeading = context.camera.heading
            // Bucket by zoom level so a small pan doesn't move every chevron.
            let meters = max(1_000, context.region.span.latitudeDelta * 111_000)
            if abs(meters - spanMeters) / spanMeters > 0.05 { spanMeters = meters }
            let bucket = pow(2, (log2(meters)).rounded())
            if bucket != visibleMeters { visibleMeters = bucket }
        }
        // Live vehicles turn with the map while it rotates, not only once it settles.
        .onMapCameraChange(frequency: .continuous) { context in
            liveVehicles.mapHeading = context.camera.heading
            liveVehicles.mapPitch = context.camera.pitch
        }
        // The drawing and the tap below must share one space: plain `.local` taps come
        // back offset by the map's top safe-area padding.
        .coordinateSpace(.named(Self.liveVehicleSpace))
        .overlay { LiveVehicleLayer(tracker: liveVehicles, proxy: proxy) }
        // Tap a live train or bus for where it's going; a tap elsewhere closes the card.
        // Simultaneous, so the map's own taps (stations, pins) still work.
        .simultaneousGesture(SpatialTapGesture(coordinateSpace: .named(Self.liveVehicleSpace)).onEnded {
            liveVehicles.select(at: $0.location)
        })
        .overlay(alignment: .top) {
            if let detail = liveVehicles.selectedDetail {
                LiveVehicleCard(detail: detail) { liveVehicles.clearSelection() }
                    // Clear of the status bar and the map buttons down the right edge.
                    .padding(.leading, 16)
                    .padding(.trailing, 76)
                    .padding(.top, 4)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.3), value: liveVehicles.selectedID)
        }
        // The map fills under the status bar (parent ignores safe area), so the
        // native compass would otherwise hug the very top. Nudge the map's top
        // safe area down so the compass sits comfortably below the status bar.
        .safeAreaPadding(.top, Self.compassTopInset)
        .onGeometryChange(for: CGSize.self) { $0.size } action: { mapSize = $0 }
        // Hides the rider from replays. On iPhone `ShellRiderMapReplayMask` covers the map
        // around the sheet instead: the map fills the window behind it, so masking the map
        // would black out the sheet too. Side-panel layouts have no such sheet.
        .postHogMask(isCentredOnUser || (usesWideLayout && controller.hidesInReplay))
        .onChange(of: location.authorizationStatus, initial: true) { _, status in
            controller.showsRider = status == .authorizedWhenInUse || status == .authorizedAlways
        }
        .onAppear { MetalPerformanceHUDSuppressor.reapplyIfNeeded() }
        // Live trains on the drawn lines and buses on the bus routes being shown;
        // stops polling in the background.
        .task(id: liveVehicleRequest.key) {
            let request = liveVehicleRequest
            liveVehicles.clearSelection()
            await liveVehicles.track(busRoutes: request.busRoutes, busSegments: request.busSegments,
                                     allBuses: request.allBuses, allBusesFilter: controller.allBusesFilter,
                                     trainLines: request.trainLines)
        }
        .task {
            guard !hasSetInitialRegion else { return }
            if hasFocusPath {
                cameraPosition = .region(regionForCoordinates(controller.focusPath))
            } else {
                cameraPosition = .region(regionForNetwork(stations: stationPoints))
            }
            hasSetInitialRegion = true
        }
        .onChange(of: controller.fitCoordinatesTrigger) { _, _ in
            isCentredOnUser = false
            withAnimation(.easeInOut(duration: 0.4)) {
                cameraPosition = .region(regionForCoordinates(controller.fitCoordinates))
            }
        }
        .onChange(of: controller.focusFitTrigger) { _, _ in
            guard hasFocusPath else { return }
            isCentredOnUser = false
            withAnimation(.easeInOut(duration: 0.4)) {
                cameraPosition = .region(regionForCoordinates(controller.focusPath))
            }
        }
        .onChange(of: controller.recenterTrigger) { _, _ in
            shouldRecenterOnUser = true
            location.requestLocationIfNeeded()
            if let userLocation = location.userLocation {
                shouldRecenterOnUser = false
                isCentredOnUser = true
                centerMap(on: userLocation.coordinate)
            }
        }
        .onChange(of: controller.fitNetworkTrigger) { _, _ in
            isCentredOnUser = false
            withAnimation(.easeInOut(duration: 0.35)) {
                cameraPosition = .region(regionForNetwork(stations: stationPoints))
            }
        }
        .onChange(of: location.userLocation) { _, newLocation in
            guard shouldRecenterOnUser, let newLocation else { return }
            shouldRecenterOnUser = false
            isCentredOnUser = true
            centerMap(on: newLocation.coordinate)
        }
        .onChange(of: controller.targetCoordinateTrigger) { _, _ in
            guard let coord = controller.targetCoordinate else { return }
            isCentredOnUser = false
            centerMap(on: coord)
        }
    }

    /// Status bar plus the Settings button: the top of the map nobody can see past.
    private static let topObscuredHeight: CGFloat = 110

    /// Centres `coordinate` in the part of the map you can actually see: below the
    /// status bar and above the sheet, whatever the phone's height or sheet detent.
    private func centerMap(on coordinate: CLLocationCoordinate2D) {
        guard coordinate.latitude.isFinite, coordinate.longitude.isFinite, CLLocationCoordinate2DIsValid(coordinate) else { return }
        withAnimation(.easeInOut(duration: 0.35)) {
            cameraPosition = .region(Self.region(centring: coordinate, in: mapSize,
                                                 sheetCover: controller.sheetCoverHeight,
                                                 topCover: Self.topObscuredHeight))
        }
    }

    /// About 6.4 km across, as before. The latitude span is set to the map's full
    /// height (with a tiny longitude span, so latitude governs the fit) which makes a
    /// point offset convert exactly into degrees.
    static func region(centring coordinate: CLLocationCoordinate2D, in size: CGSize,
                       sheetCover: CGFloat, topCover: CGFloat) -> MKCoordinateRegion {
        let widthDegrees: CLLocationDegrees = 0.08
        guard size.width > 0, size.height > 0 else {
            return MKCoordinateRegion(center: coordinate,
                                      span: MKCoordinateSpan(latitudeDelta: widthDegrees, longitudeDelta: widthDegrees))
        }
        let cosLat = max(0.2, cos(coordinate.latitude * .pi / 180))
        let latDelta = widthDegrees * cosLat * Double(size.height / size.width)
        // Keep at least a sliver visible if the sheet is nearly full height.
        let visibleBottom = max(topCover + 120, size.height - sheetCover)
        let targetY = (min(topCover, visibleBottom - 120) + visibleBottom) / 2
        let offsetPoints = size.height / 2 - targetY
        let center = CLLocationCoordinate2D(
            latitude: coordinate.latitude - latDelta * Double(offsetPoints / size.height),
            longitude: coordinate.longitude)
        guard CLLocationCoordinate2DIsValid(center) else {
            return MKCoordinateRegion(center: coordinate,
                                      span: MKCoordinateSpan(latitudeDelta: widthDegrees, longitudeDelta: widthDegrees))
        }
        return MKCoordinateRegion(center: center,
                                  span: MKCoordinateSpan(latitudeDelta: latDelta, longitudeDelta: 0.0001))
    }

    /// Fits an arbitrary coordinate path with padding, biased upward so the path
    /// sits above the sheet.
    private func regionForCoordinates(_ coords: [CLLocationCoordinate2D]) -> MKCoordinateRegion {
        let validCoords = coords.filter {
            $0.latitude.isFinite && $0.longitude.isFinite && CLLocationCoordinate2DIsValid($0)
        }
        guard let first = validCoords.first else {
            return regionForNetwork(stations: stationPoints)
        }
        var minLat = first.latitude, maxLat = first.latitude
        var minLon = first.longitude, maxLon = first.longitude
        for c in validCoords {
            minLat = min(minLat, c.latitude); maxLat = max(maxLat, c.latitude)
            minLon = min(minLon, c.longitude); maxLon = max(maxLon, c.longitude)
        }
        let latDelta = max(0.04, (maxLat - minLat) * 2.0)
        let lonDelta = max(0.04, (maxLon - minLon) * 1.5)
        guard latDelta.isFinite, lonDelta.isFinite else {
            return regionForNetwork(stations: stationPoints)
        }
        // Shift center south so the path rides in the upper (visible) half above the sheet.
        let center = CLLocationCoordinate2D(
            latitude: (minLat + maxLat) / 2.0 - latDelta * 0.18,
            longitude: (minLon + maxLon) / 2.0
        )
        guard center.latitude.isFinite, center.longitude.isFinite, CLLocationCoordinate2DIsValid(center) else {
            return regionForNetwork(stations: stationPoints)
        }
        return MKCoordinateRegion(
            center: center,
            span: MKCoordinateSpan(latitudeDelta: latDelta, longitudeDelta: lonDelta)
        )
    }

    private func regionForNetwork(stations: [MapStationPoint]) -> MKCoordinateRegion {
        guard let first = stations.first else {
            return MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: 43.6452, longitude: -79.3806),
                span: MKCoordinateSpan(latitudeDelta: 1.0, longitudeDelta: 1.0)
            )
        }

        var minLat = first.coordinate.latitude
        var maxLat = first.coordinate.latitude
        var minLon = first.coordinate.longitude
        var maxLon = first.coordinate.longitude

        for station in stations {
            minLat = min(minLat, station.coordinate.latitude)
            maxLat = max(maxLat, station.coordinate.latitude)
            minLon = min(minLon, station.coordinate.longitude)
            maxLon = max(maxLon, station.coordinate.longitude)
        }

        // When the sheet is up (e.g. Union at medium height) it covers the
        // bottom ~half, so zoom out more and push the network into the upper
        // portion so the southern ends aren't hidden behind the sheet.
        let sheetUp = !controller.isMapForward
        let latMultiplier = sheetUp ? 2.35 : 1.35
        let lonMultiplier = sheetUp ? 1.9 : 1.1
        let minSpan: CLLocationDegrees = sheetUp ? 0.28 : 0.12
        let biasFraction = sheetUp ? 0.24 : 0.0

        let latDelta = max(minSpan, (maxLat - minLat) * latMultiplier)
        let lonDelta = max(minSpan, (maxLon - minLon) * lonMultiplier)
        // Shift the center south so the mapped content rides in the upper
        // (visible) half above the sheet.
        let center = CLLocationCoordinate2D(
            latitude: (minLat + maxLat) / 2.0 - latDelta * biasFraction,
            longitude: (minLon + maxLon) / 2.0
        )

        return MKCoordinateRegion(
            center: center,
            span: MKCoordinateSpan(latitudeDelta: latDelta, longitudeDelta: lonDelta)
        )
    }
}
