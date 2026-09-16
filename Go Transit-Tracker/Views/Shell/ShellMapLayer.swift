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

/// Which GO lines the persistent map draws.
enum ShellMapLineMode: Hashable {
    /// Only the lines used by the rider's My Trains list.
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
        case .explore: return "Explore"
        case .standard: return "Transit"
        case .hybrid: return "Hybrid"
        case .satellite: return "Satellite"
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
    /// Base map layer (standard / hybrid / satellite) chosen from the map-layer menu.
    @Published var mapStyleMode: ShellMapStyleMode = .standard

    /// Coordinates of the currently focused My Trains trip path (highlighted on
    /// the persistent map). Empty = show the plain network.
    @Published private(set) var focusPath: [CLLocationCoordinate2D] = []
    /// GO line color for the focused trip highlight (official `route_color`).
    @Published private(set) var focusPathLineCode: String?
    /// Bumped whenever the focus path changes so the layer re-fits the camera.
    @Published private(set) var focusFitTrigger = 0

    // MARK: Line visibility
    /// Default: follow the rider's My Trains lines only (not the whole network).
    @Published var lineMode: ShellMapLineMode = .myTrains
    /// Line codes chosen in `.custom` mode.
    @Published var customLineCodes: Set<String> = []
    /// Line codes used by the rider's My Trains list (pushed from the shell root).
    @Published var myTrainsLineCodes: Set<String> = []

    private var allLineCodes: Set<String> { Set(GOLine.all.map(\.code)) }

    /// The line codes the map should currently draw.
    var visibleLineCodes: Set<String> {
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

    func recenterOnUser() { recenterTrigger &+= 1 }
    func fitNetwork() { fitNetworkTrigger &+= 1 }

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

    /// Sets the highlighted My Trains path; no-op if unchanged.
    func setFocusPath(_ coords: [CLLocationCoordinate2D], lineCode: String? = nil) {
        let pathChanged = Self.signature(coords) != Self.signature(focusPath)
        let lineChanged = focusPathLineCode != lineCode
        guard pathChanged || lineChanged else { return }
        focusPath = coords
        focusPathLineCode = lineCode
        if pathChanged { focusFitTrigger &+= 1 }
    }

    private static func signature(_ coords: [CLLocationCoordinate2D]) -> String {
        coords.map { String(format: "%.4f,%.4f", $0.latitude, $0.longitude) }.joined(separator: "|")
    }
}

struct ShellMapLayer: View {
    @ObservedObject var controller: ShellMapController
    @ObservedObject private var stationCatalog = StationCatalog.shared
    @StateObject private var location = LocationManager()

    var onSelectStation: (MapStationPoint) -> Void = { _ in }

    @State private var cameraPosition: MapCameraPosition = .automatic
    @State private var hasSetInitialRegion = false
    @State private var shouldRecenterOnUser = false

    private static let userLocationFill = Color(hex: "#006847")
    private var hasFocusPath: Bool { controller.focusPath.count >= 2 }

    private var focusPathColor: Color {
        if let code = controller.focusPathLineCode,
           let line = GOLine.find(code: code) {
            return Color(hex: line.color)
        }
        return Color(hex: GOLine.find(code: "LW")?.color ?? "#00853F")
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

    private func focusEndpoint(fill: Color) -> some View {
        Circle()
            .fill(fill)
            .frame(width: 14, height: 14)
            .overlay(Circle().stroke(.white, lineWidth: 3))
            .shadow(color: .black.opacity(0.25), radius: 3, y: 1)
    }

    private var visibleLineCodes: Set<String> { controller.visibleLineCodes }

    private var stationPoints: [MapStationPoint] {
        let visible = visibleLineCodes
        return stationCatalog.stations.compactMap { station in
            // Only stations served by a currently visible line (keeps the map
            // focused on My Trains content instead of every rail).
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
        return GOLine.all.compactMap { line in
            guard visible.contains(line.code) else { return nil }
            let stations = GOStation.stations(forLine: line.code)
            guard stations.count > 1 else { return nil }
            return MapLineOverlay(
                id: line.code,
                lineCode: line.code,
                color: Color(hex: line.color),
                coordinates: stations.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
            )
        }
    }

    var body: some View {
        Map(position: $cameraPosition, interactionModes: .all) {
            ForEach(lineOverlays) { line in
                MapPolyline(coordinates: line.coordinates)
                    .stroke(line.color.opacity(hasFocusPath ? 0.28 : 1), lineWidth: 4)
            }

            // Highlighted My Trains path — white casing + official GO line color.
            if hasFocusPath {
                MapPolyline(coordinates: controller.focusPath)
                    .stroke(.white, style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))
                MapPolyline(coordinates: controller.focusPath)
                    .stroke(focusPathColor, style: StrokeStyle(lineWidth: 5, lineCap: .round, lineJoin: .round))

                if let start = controller.focusPath.first {
                    Annotation("Origin", coordinate: start) { focusEndpoint(fill: Self.userLocationFill) }
                }
                if let end = controller.focusPath.last {
                    Annotation("Destination", coordinate: end) { focusEndpoint(fill: focusPathColor) }
                }
            }

            ForEach(stationPoints) { station in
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
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                .foregroundColor(.primary)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 2)
                                .background(.thinMaterial, in: Capsule())
                        }
                    }
                    .buttonStyle(.plain)
                }
            }

            UserAnnotation {
                ZStack {
                    Circle()
                        .fill(Self.userLocationFill)
                        .frame(width: 18, height: 18)
                    Circle()
                        .stroke(Color.lime, lineWidth: 3)
                        .frame(width: 18, height: 18)
                }
                .shadow(color: Color.black.opacity(0.25), radius: 4, y: 1)
                .accessibilityLabel("Your location")
            }
        }
        .mapStyle(mapStyle)
        .task {
            guard !hasSetInitialRegion else { return }
            if hasFocusPath {
                cameraPosition = .region(regionForCoordinates(controller.focusPath))
            } else {
                cameraPosition = .region(regionForNetwork(stations: stationPoints))
            }
            hasSetInitialRegion = true
        }
        .onChange(of: controller.focusFitTrigger) { _, _ in
            guard hasFocusPath else { return }
            withAnimation(.easeInOut(duration: 0.4)) {
                cameraPosition = .region(regionForCoordinates(controller.focusPath))
            }
        }
        .onChange(of: controller.recenterTrigger) { _, _ in
            shouldRecenterOnUser = true
            location.requestLocationIfNeeded()
            if let userLocation = location.userLocation {
                shouldRecenterOnUser = false
                centerMap(on: userLocation.coordinate)
            }
        }
        .onChange(of: controller.fitNetworkTrigger) { _, _ in
            withAnimation(.easeInOut(duration: 0.35)) {
                cameraPosition = .region(regionForNetwork(stations: stationPoints))
            }
        }
        .onChange(of: location.userLocation) { _, newLocation in
            guard shouldRecenterOnUser, let newLocation else { return }
            shouldRecenterOnUser = false
            centerMap(on: newLocation.coordinate)
        }
    }

    private func centerMap(on coordinate: CLLocationCoordinate2D) {
        withAnimation(.easeInOut(duration: 0.35)) {
            cameraPosition = .region(
                MKCoordinateRegion(
                    center: coordinate,
                    span: MKCoordinateSpan(latitudeDelta: 0.08, longitudeDelta: 0.08)
                )
            )
        }
    }

    /// Fits an arbitrary coordinate path with padding, biased upward so the path
    /// sits above the sheet.
    private func regionForCoordinates(_ coords: [CLLocationCoordinate2D]) -> MKCoordinateRegion {
        guard let first = coords.first else {
            return regionForNetwork(stations: stationPoints)
        }
        var minLat = first.latitude, maxLat = first.latitude
        var minLon = first.longitude, maxLon = first.longitude
        for c in coords {
            minLat = min(minLat, c.latitude); maxLat = max(maxLat, c.latitude)
            minLon = min(minLon, c.longitude); maxLon = max(maxLon, c.longitude)
        }
        let latDelta = max(0.04, (maxLat - minLat) * 2.0)
        let lonDelta = max(0.04, (maxLon - minLon) * 1.5)
        // Shift center south so the path rides in the upper (visible) half above the sheet.
        let center = CLLocationCoordinate2D(
            latitude: (minLat + maxLat) / 2.0 - latDelta * 0.18,
            longitude: (minLon + maxLon) / 2.0
        )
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
