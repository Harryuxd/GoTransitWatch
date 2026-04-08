import SwiftUI
import MapKit

struct MapLineOverlay: Identifiable {
    let id: String
    let lineCode: String
    let color: Color
    let coordinates: [CLLocationCoordinate2D]
}

struct MapStationPoint: Identifiable {
    let id: String
    let stopCode: String
    let title: String
    let coordinate: CLLocationCoordinate2D
    let servedLines: [String]

    var markerColor: Color {
        if stopCode == "UN" {
            return Color("GOGreen")
        }

        if let firstLine = servedLines.first,
           let line = GOLine.find(code: firstLine) {
            return Color(hex: line.color)
        }

        return Color("GOGreen")
    }
}

struct MapView: View {
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @State private var cameraPosition: MapCameraPosition = .automatic
    @State private var hasSetInitialRegion = false

    private let stationPoints: [MapStationPoint] = GOStation.all.map { station in
        MapStationPoint(
            id: station.stopCode,
            stopCode: station.stopCode,
            title: station.displayName,
            coordinate: CLLocationCoordinate2D(latitude: station.latitude, longitude: station.longitude),
            servedLines: station.lines
        )
    }

    private let lineOverlays: [MapLineOverlay] = GOLine.all.compactMap { line in
        let stations = GOStation.stations(forLine: line.code)
        guard stations.count > 1 else { return nil }
        return MapLineOverlay(
            id: line.code,
            lineCode: line.code,
            color: Color(hex: line.color),
            coordinates: stations.map { CLLocationCoordinate2D(latitude: $0.latitude, longitude: $0.longitude) }
        )
    }

    private var legendItems: [MapLineOverlay] {
        lineOverlays.sorted { lhs, rhs in
            let lhsIndex = GOLine.all.firstIndex(where: { $0.code == lhs.lineCode }) ?? 0
            let rhsIndex = GOLine.all.firstIndex(where: { $0.code == rhs.lineCode }) ?? 0
            return lhsIndex < rhsIndex
        }
    }

    var body: some View {
        NavigationStack {
            Map(position: $cameraPosition, interactionModes: .all) {
                ForEach(lineOverlays) { line in
                    MapPolyline(coordinates: line.coordinates)
                        .stroke(line.color, lineWidth: 4)
                }

                ForEach(stationPoints) { station in
                    Annotation(station.title, coordinate: station.coordinate) {
                        VStack(spacing: 3) {
                            Circle()
                                .fill(station.markerColor)
                                .frame(width: station.stopCode == "UN" ? 14 : 10, height: station.stopCode == "UN" ? 14 : 10)
                                .overlay(
                                    Circle()
                                        .stroke(.white, lineWidth: station.stopCode == "UN" ? 2.5 : 2)
                                )
                            Text(station.stopCode)
                                .font(.system(size: 9, weight: .bold, design: .monospaced))
                                .foregroundColor(.primary)
                                .padding(.horizontal, 4)
                                .padding(.vertical, 2)
                                .background(.thinMaterial, in: Capsule())
                        }
                    }
                }

                UserAnnotation()
            }
            .mapStyle(.standard(elevation: .realistic))
            .mapControls {
                MapUserLocationButton()
                MapCompass()
                MapScaleView()
            }
            .navigationTitle("GO Map")
            .navigationBarTitleDisplayMode(.inline)
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 8) {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(legendItems) { item in
                                HStack(spacing: 6) {
                                    Circle()
                                        .fill(item.color)
                                        .frame(width: 9, height: 9)
                                    Text(item.lineCode)
                                        .font(.system(size: 10, weight: .black, design: .monospaced))
                                    Text(GOLine.find(code: item.lineCode)?.name ?? item.lineCode)
                                        .font(.system(size: 11, weight: .semibold))
                                }
                                .foregroundColor(.primary)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .background(
                                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                                        .fill(Color.white)
                                )
                            }
                        }
                        .padding(.horizontal, 12)
                        .padding(.top, 8)
                    }

                    AdBannerPlacementView(placement: .map)
                        .padding(.horizontal, 12)
                        .padding(.bottom, 6)
                }
                .background(Color.clear)
            }
            .task {
                guard !hasSetInitialRegion else { return }
                cameraPosition = .region(regionForNetwork(stations: stationPoints))
                hasSetInitialRegion = true
            }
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
