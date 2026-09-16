//
//  MapView.swift
//  Go Transit-Tracker
//
//  Full-screen dark map canvas with official GO line colors. Lime location
//  control floats above the tab bar (safe area). Station taps open
//  StationDetailSheet. User location renders as a dark-green disc with a lime
//  ring. No top nav bar — the map is edge-to-edge under the status bar.
//

import SwiftUI
import MapKit

struct MapLineOverlay: Identifiable {
    let id: String
    let lineCode: String
    let color: Color
    let coordinates: [CLLocationCoordinate2D]
}

struct MapStationPoint: Identifiable, Hashable {
    let id: String
    let stopCode: String
    let title: String
    let coordinate: CLLocationCoordinate2D
    let servedLines: [String]

    var markerColor: Color {
        if stopCode == "UN" {
            return Color.lime
        }

        if let firstLine = servedLines.first,
           let line = GOLine.find(code: firstLine) {
            return Color(hex: line.color)
        }

        return Color.lime
    }

    static func == (lhs: MapStationPoint, rhs: MapStationPoint) -> Bool {
        lhs.id == rhs.id
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

struct MapView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @EnvironmentObject private var appShellNavigation: AppShellNavigationModel
    @StateObject private var location = LocationManager()
    @ObservedObject private var stationCatalog = StationCatalog.shared
    @State private var cameraPosition: MapCameraPosition = .automatic
    @State private var hasSetInitialRegion = false
    /// Presented via sheet on explicit annotation tap — never auto-selected on load.
    @State private var selectedStation: MapStationPoint?
    @State private var isMapBootstrapping = true
    @State private var shouldRecenterOnUser = false

    /// Dark GO green for the user location disc (lime ring sits on top).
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
        NavigationStack {
            ZStack {
                mapCanvas
                    // Full-bleed map only — keep floating controls in the safe area.
                    .ignoresSafeArea()

                if isMapBootstrapping {
                    MapLoadingOverlay()
                }

                VStack {
                    Spacer()
                    HStack {
                        Spacer()
                        mapLocationButton
                            .padding(.trailing, 16)
                            .padding(.bottom, 16)
                    }
                }
            }
            .toolbar(.hidden, for: .navigationBar)
            .sheet(item: $selectedStation, onDismiss: {
                selectedStation = nil
            }) { station in
                StationDetailSheet(
                    station: station,
                    userLocation: location.userLocation
                )
                .environmentObject(settings)
                .environmentObject(entitlementManager)
                .environmentObject(appShellNavigation)
            }
            .task {
                guard !hasSetInitialRegion else { return }
                cameraPosition = .region(regionForNetwork(stations: stationPoints))
                hasSetInitialRegion = true
                withAnimation(.easeOut(duration: 0.22)) {
                    isMapBootstrapping = false
                }
            }
            .onChange(of: location.userLocation) { _, newLocation in
                guard shouldRecenterOnUser, let newLocation else { return }
                shouldRecenterOnUser = false
                centerMap(on: newLocation.coordinate)
            }
        }
    }

    private var mapCanvas: some View {
        Map(position: $cameraPosition, interactionModes: .all) {
            ForEach(lineOverlays) { line in
                MapPolyline(coordinates: line.coordinates)
                    .stroke(line.color, lineWidth: 4)
            }

            ForEach(stationPoints) { station in
                Annotation(station.title, coordinate: station.coordinate) {
                    Button {
                        selectedStation = station
                    } label: {
                        VStack(spacing: 3) {
                            Circle()
                                .fill(station.markerColor)
                                .frame(width: station.stopCode == "UN" ? 14 : 10, height: station.stopCode == "UN" ? 14 : 10)
                                .overlay(
                                    Circle()
                                        .stroke(.white, lineWidth: station.stopCode == "UN" ? 2.5 : 2)
                                )
                                .shadow(
                                    color: selectedStation?.id == station.id
                                        ? station.markerColor.opacity(0.45)
                                        : .clear,
                                    radius: 10,
                                    y: 3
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

            // Dark green disc + lime ring (replaces the default blue user puck).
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
    }

    private var mapLocationButton: some View {
        Button {
            shouldRecenterOnUser = true
            location.requestLocationIfNeeded()
            if let userLocation = location.userLocation {
                shouldRecenterOnUser = false
                centerMap(on: userLocation.coordinate)
            }
        } label: {
            Image(systemName: "location.fill")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color.contrastTextOnLime)
                .frame(width: 48, height: 48)
                .background(Color.lime, in: Circle())
                .shadow(color: Color.black.opacity(0.22), radius: 10, y: 4)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Center map on your location")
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
        let latDelta = max(0.12, (maxLat - minLat) * 1.02)
        let lonDelta = max(0.12, (maxLon - minLon) * 1.02)

        return MKCoordinateRegion(
            center: center,
            span: MKCoordinateSpan(latitudeDelta: latDelta, longitudeDelta: lonDelta)
        )
    }
}

private struct MapLoadingOverlay: View {
    var body: some View {
        ZStack {
            Color.ink.opacity(0.72)
                .ignoresSafeArea()

            VStack(spacing: 18) {
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(Color.elevatedInk)
                    .frame(maxWidth: 540)
                    .frame(height: 210)
                    .overlay(alignment: .topLeading) {
                        VStack(alignment: .leading, spacing: 8) {
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(Color(UIColor.tertiarySystemFill))
                                .frame(width: 140, height: 12)
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(Color(UIColor.tertiarySystemFill))
                                .frame(width: 210, height: 10)
                        }
                        .padding(14)
                    }
                    .redacted(reason: .placeholder)
                    .shimmering()

                Text("Loading GO map…")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 20)
        }
        .allowsHitTesting(true)
    }
}
