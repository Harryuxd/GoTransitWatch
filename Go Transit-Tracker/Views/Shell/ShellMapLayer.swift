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

@MainActor
final class ShellMapController: ObservableObject {
    /// Bump to recenter on the user's location.
    @Published var recenterTrigger = 0
    /// Bump to fit the whole GO network in view.
    @Published var fitNetworkTrigger = 0
    /// When true the sheet is minimized (Map tab) so the map takes focus.
    @Published var isMapForward = false

    func recenterOnUser() { recenterTrigger &+= 1 }
    func fitNetwork() { fitNetworkTrigger &+= 1 }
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

    private var stationPoints: [MapStationPoint] {
        stationCatalog.stations.map { station in
            MapStationPoint(
                id: station.stopCode,
                stopCode: station.stopCode,
                title: station.displayName,
                coordinate: CLLocationCoordinate2D(latitude: station.latitude, longitude: station.longitude),
                servedLines: station.lines
            )
        }
    }

    private var lineOverlays: [MapLineOverlay] {
        GOLine.all.compactMap { line in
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
                    .stroke(line.color, lineWidth: 4)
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
        .mapStyle(.standard(elevation: .realistic, emphasis: .muted, pointsOfInterest: .excludingAll, showsTraffic: false))
        .task {
            guard !hasSetInitialRegion else { return }
            cameraPosition = .region(regionForNetwork(stations: stationPoints))
            hasSetInitialRegion = true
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

        let center = CLLocationCoordinate2D(
            latitude: (minLat + maxLat) / 2.0,
            longitude: (minLon + maxLon) / 2.0
        )
        // Bias the fit downward a touch so the network sits above the sheet.
        let latDelta = max(0.12, (maxLat - minLat) * 1.35)
        let lonDelta = max(0.12, (maxLon - minLon) * 1.1)

        return MKCoordinateRegion(
            center: center,
            span: MKCoordinateSpan(latitudeDelta: latDelta, longitudeDelta: lonDelta)
        )
    }
}
