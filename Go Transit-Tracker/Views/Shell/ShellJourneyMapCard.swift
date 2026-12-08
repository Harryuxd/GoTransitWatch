//
//  ShellJourneyMapCard.swift
//  Go Transit-Tracker
//
//  Trip details for buses and combined trips: every vehicle's path, in its own colour.
//  A picture in the scrolling sheet (a live map there is expensive); tap for the real one.
//

import MapKit
import PostHog
import SwiftUI

struct ShellJourneyMapCard: View {
    let legs: [GoViewModel.JourneyLeg]
    @State private var segments: [SearchJourneyMap.Segment] = []
    @State private var phase: Phase = .loading
    @State private var isExpanded = false

    /// Loading shows a skeleton until the road shapes resolve. Loaded draws them. Failed (or
    /// still loading after `fallbackDelay`) draws stop-to-stop lines, so the card never sits
    /// blank, and a late shape still replaces those lines.
    private enum Phase { case loading, loaded, failed }
    private static let fallbackDelay: Duration = .milliseconds(1500)

    /// Same footprint as the loaded map, for the sheet's first frame and while shapes load.
    struct Skeleton: View {
        var body: some View {
            RoundedRectangle(cornerRadius: 18)
                .fill(ShellTheme.secondaryText.opacity(0.12))
                .frame(height: 200)
                .shimmering()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(Text("Loading map"))
        }
    }

    var body: some View {
        Group {
            if phase == .loading {
                Skeleton()
            } else if segments.isEmpty {
                Color.clear.frame(height: 0)
            } else {
                Button { isExpanded = true } label: {
                    TripCorridorStaticMap(
                        fullCoordinates: segments.flatMap(\.coordinates),
                        passedCoordinates: [], upcomingCoordinates: [],
                        segments: segments.map { .init(coordinates: $0.coordinates, color: Self.color($0), walking: $0.walking) },
                        stopPins: pins, trainCoordinate: nil, lineColor: segments.first.map { Self.color($0) } ?? ShellTheme.accent
                    )
                    .frame(height: 200)
                    .overlay(alignment: .topTrailing) {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.footnote.weight(.bold))
                            .foregroundStyle(ShellTheme.primaryText)
                            .frame(width: 34, height: 34)
                            .background(.regularMaterial, in: Circle())
                            .padding(10)
                            .accessibilityHidden(true)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Trip map")
                .accessibilityHint("Opens the map full screen")
                .postHogMask()
            }
        }
        .task(id: legs) { await load() }
        .sheet(isPresented: $isExpanded) { expanded }
    }

    private var expanded: some View {
        NavigationStack {
            Map(initialPosition: .region(MKCoordinateRegion(fitting: segments.flatMap(\.coordinates)))) {
                ForEach(segments) { segment in
                    MapPolyline(coordinates: segment.coordinates)
                        .stroke(Self.color(segment), style: StrokeStyle(lineWidth: segment.walking ? 3 : 5, lineCap: .round,
                                                                        lineJoin: .round, dash: segment.walking ? [0.5, 6] : []))
                }
                ForEach(Array(stopLabels.enumerated()), id: \.offset) { _, stop in
                    Marker(stop.name, systemImage: "mappin", coordinate: stop.coordinate).tint(Color("TransitGreen"))
                }
            }
            .mapStyle(.standard(elevation: .flat, emphasis: .muted, pointsOfInterest: .excludingAll))
            .postHogMask()
            .ignoresSafeArea(edges: .bottom)
            .navigationTitle("Trip map")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", systemImage: "checkmark") { isExpanded = false } } }
        }
        .presentationDetents([.large])
        .appPreferredColorScheme()
    }

    private static func color(_ segment: SearchJourneyMap.Segment) -> Color {
        if segment.walking { return Color(uiColor: .label) }
        if let line = GOLine.find(code: segment.lineCode) { return line.displayColor }
        return GOBusRouteColor.fill(for: segment.lineCode ?? "GO")
    }

    /// Where the rider gets on, changes and gets off.
    private var stopLabels: [(name: String, coordinate: CLLocationCoordinate2D)] {
        var seen = Set<String>()
        return legs.flatMap { [($0.boardStopCode, $0.boardStopName), ($0.alightStopCode, $0.alightStopName)] }.compactMap { code, name in
            guard let code, seen.insert(code).inserted, let point = GOStopCoordinateDirectory.coordinate(forCode: code) else { return nil }
            return (name ?? code, .init(latitude: point.latitude, longitude: point.longitude))
        }
    }

    private var pins: [TripCorridorStaticMap.StopPin] {
        let stops = stopLabels
        return stops.enumerated().map {
            .init(coordinate: $0.element.coordinate, passed: false, isBoarding: $0.offset == 0, isDestination: $0.offset == stops.count - 1)
        }
    }

    private func load() async {
        phase = .loading
        let stopToStop = SearchJourneyMap.segments(legs: legs)
        let requests = legs.compactMap { leg -> GOBusMapGeometry.Request? in
            guard leg.mode == .bus, let number = leg.tripNumber, let line = leg.lineCode, let date = leg.departDate,
                  let board = leg.boardStopCode, let alight = leg.alightStopCode else { return nil }
            return .init(id: leg.id, number: number, line: line, date: date, from: board, to: alight)
        }
        guard !requests.isEmpty else {
            segments = stopToStop
            phase = .loaded
            return
        }
        // A cold GTFS feed can take seconds; show stop-to-stop lines rather than a long skeleton.
        let fallback = Task {
            try? await Task.sleep(for: Self.fallbackDelay)
            guard !Task.isCancelled, phase == .loading else { return }
            segments = stopToStop
            phase = .failed
        }
        defer { fallback.cancel() }
        let paths = try? await GOBusGTFSSchedule.shared.mapPaths(for: requests)
        guard !Task.isCancelled else { return }
        if let paths {
            // A leg GTFS has no shape for keeps its stop-to-stop line.
            segments = SearchJourneyMap.segments(legs: legs, busPaths: paths.filter { $0.value.count >= 2 })
            phase = .loaded
        } else {
            segments = stopToStop
            phase = .failed
        }
    }
}

extension MKCoordinateRegion {
    init(fitting points: [CLLocationCoordinate2D]) {
        let lats = points.map(\.latitude), lons = points.map(\.longitude)
        let south = lats.min() ?? 43.65, north = lats.max() ?? 43.65
        let west = lons.min() ?? -79.38, east = lons.max() ?? -79.38
        self.init(center: .init(latitude: (south + north) / 2, longitude: (west + east) / 2),
                  span: .init(latitudeDelta: max(0.008, (north - south) * 1.5), longitudeDelta: max(0.008, (east - west) * 1.5)))
    }
}
