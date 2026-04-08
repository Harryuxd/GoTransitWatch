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
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @EnvironmentObject private var appShellNavigation: AppShellNavigationModel
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @State private var cameraPosition: MapCameraPosition = .automatic
    @State private var hasSetInitialRegion = false
    @State private var selectedStation: MapStationPoint?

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

    private var isPadLayout: Bool {
        isPadRegularLayout(horizontalSizeClass)
    }

    var body: some View {
        NavigationStack {
            Group {
                if isPadLayout {
                    HStack(spacing: 0) {
                        mapCanvas
                        Divider()
                        mapSidePanel
                            .frame(width: IPadPolish.sidePanelWidth)
                    }
                } else {
                    mapCanvas
                        .safeAreaInset(edge: .bottom) {
                            VStack(spacing: 8) {
                                legendScroll
                                AdBannerPlacementView(placement: .map)
                                    .padding(.horizontal, 12)
                                    .padding(.bottom, 6)
                            }
                            .background(Color.clear)
                        }
                }
            }
            .navigationTitle(isPadLayout ? "GO Map" : "")
            .navigationBarTitleDisplayMode(.inline)
            .task {
                guard !hasSetInitialRegion else { return }
                cameraPosition = .region(regionForNetwork(stations: stationPoints))
                hasSetInitialRegion = true
                if selectedStation == nil {
                    selectedStation = stationPoints.first(where: { $0.stopCode == "UN" }) ?? stationPoints.first
                }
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
                                .shadow(color: selectedStation?.id == station.id ? station.markerColor.opacity(0.45) : .clear, radius: 10, y: 3)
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

            UserAnnotation()
        }
        .mapStyle(.standard(elevation: .realistic))
        .mapControls {
            MapUserLocationButton()
            MapCompass()
            MapScaleView()
        }
    }

    private var legendScroll: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(legendItems) { item in
                    legendPill(for: item)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
        }
    }

    private var mapSidePanel: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Selected station")
                        .font(.system(size: 12, weight: .black, design: .monospaced))
                        .foregroundStyle(Color("GOGreen").opacity(0.88))
                        .tracking(0.8)

                    if let selectedStation {
                        VStack(alignment: .leading, spacing: 14) {
                            Text(selectedStation.title)
                                .font(.system(size: 28, weight: .black, design: .rounded))
                                .foregroundStyle(.primary)
                                .lineLimit(2)

                            HStack(spacing: 10) {
                                Text(selectedStation.stopCode)
                                    .font(.system(size: 12, weight: .black, design: .monospaced))
                                    .foregroundStyle(Color("GOGreen"))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 6)
                                    .background(Color("GOGreen").opacity(0.08))
                                    .clipShape(Capsule())

                                Text("\(selectedStation.servedLines.count) line\(selectedStation.servedLines.count == 1 ? "" : "s")")
                                    .font(.system(size: 12, weight: .semibold))
                                    .foregroundStyle(.secondary)
                            }

                            VStack(alignment: .leading, spacing: 10) {
                                Text("Served lines")
                                    .font(.system(size: 12, weight: .bold))
                                    .foregroundStyle(.secondary)

                                FlowLayout(spacing: 8) {
                                    ForEach(selectedStation.servedLines, id: \.self) { code in
                                        if let line = GOLine.find(code: code) {
                                            stationLineChip(code: code, name: line.name, color: Color(hex: line.color))
                                        }
                                    }
                                }
                            }

                            VStack(spacing: 12) {
                                Button {
                                    appShellNavigation.openRoute(
                                        fromCode: selectedStation.stopCode,
                                        toCode: settings.lastToStopCode ?? "UN",
                                        settings: settings
                                    )
                                } label: {
                                    Label("Use as departure station", systemImage: "arrow.up.right")
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(Color("GOGreen"))

                                Button {
                                    appShellNavigation.openRoute(
                                        fromCode: settings.lastFromStopCode ?? "UN",
                                        toCode: selectedStation.stopCode,
                                        settings: settings
                                    )
                                } label: {
                                    Label("Use as arrival station", systemImage: "arrow.down.right")
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                }
                                .buttonStyle(.bordered)
                                .tint(Color("GOGreen"))
                            }
                        }
                    } else {
                        Text("Select a station on the map to inspect served lines and jump into Schedule.")
                            .font(.system(size: 14, weight: .medium))
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(24)
                .background(Color(UIColor.systemBackground))
                .clipShape(RoundedRectangle(cornerRadius: IPadPolish.cardCornerRadius, style: .continuous))
                .shadow(color: IPadPolish.shadowColor, radius: IPadPolish.shadowRadius, y: IPadPolish.shadowYOffset)

                VStack(alignment: .leading, spacing: 12) {
                    Text("Network legend")
                        .font(.system(size: 11, weight: .black, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .tracking(0.7)
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(legendItems) { item in
                            legendPill(for: item)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(20)
                .background(Color.white.opacity(0.86))
                .clipShape(RoundedRectangle(cornerRadius: IPadPolish.quietCardCornerRadius, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: IPadPolish.quietCardCornerRadius, style: .continuous)
                        .stroke(Color.black.opacity(0.03), lineWidth: 1)
                }
                .shadow(color: Color.black.opacity(0.03), radius: 10, y: 4)

                AdBannerPlacementView(placement: .map)
                    .padding(.top, 2)
            }
            .padding(20)
        }
        .background(Color(UIColor.systemGroupedBackground))
    }

    private func legendPill(for item: MapLineOverlay) -> some View {
        HStack(spacing: 6) {
            Circle()
                .fill(item.color)
                .frame(width: 8, height: 8)
            Text(item.lineCode)
                .font(.system(size: 9, weight: .black, design: .monospaced))
            Text(GOLine.find(code: item.lineCode)?.name ?? item.lineCode)
                .font(.system(size: 10, weight: .semibold))
        }
        .foregroundColor(.primary)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.white)
        )
    }

    private func stationLineChip(code: String, name: String, color: Color) -> some View {
        HStack(spacing: 6) {
            Text(code)
                .font(.system(size: 10, weight: .black, design: .monospaced))
            Text(name)
                .font(.system(size: 11, weight: .semibold))
                .lineLimit(1)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(color)
        .clipShape(Capsule())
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

private struct FlowLayout<Content: View>: View {
    let spacing: CGFloat
    let content: Content

    init(spacing: CGFloat, @ViewBuilder content: () -> Content) {
        self.spacing = spacing
        self.content = content()
    }

    var body: some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
    }
}
