//
//  TripCorridorStaticMap.swift
//  Go Transit-Tracker
//
//  Inline route map for trip detail rendered as an `MKMapSnapshotter` image
//  instead of a live `Map`. A live MapKit map inside the scrolling sheet pegs
//  the CPU on device; the snapshot regenerates only when the corridor or live
//  train position actually changes. The full interactive map still opens from
//  the expand control.
//

import SwiftUI
import MapKit

struct TripCorridorStaticMap: View {
    struct StopPin {
        let coordinate: CLLocationCoordinate2D
        let passed: Bool
        let isBoarding: Bool
        let isDestination: Bool
    }

    /// A combined trip's legs, each in its own colour.
    struct Segment {
        let coordinates: [CLLocationCoordinate2D]
        let color: Color
        let walking: Bool
    }

    var fullCoordinates: [CLLocationCoordinate2D]
    var passedCoordinates: [CLLocationCoordinate2D]
    var upcomingCoordinates: [CLLocationCoordinate2D]
    var connector: [CLLocationCoordinate2D]? = nil
    var segments: [Segment] = []
    var stopPins: [StopPin]
    var trainCoordinate: CLLocationCoordinate2D?
    var trainHeading: Double? = nil
    var trainFormation: MapTrainFormation? = nil
    var lineColor: Color
    var cornerRadius: CGFloat = 16

    @State private var image: UIImage?
    @State private var renderedSignature = ""
    @State private var renderTask: Task<Void, Never>?
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        GeometryReader { geo in
            ZStack {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(ShellTheme.cardBorder.opacity(0.4))

                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .task(id: signature(size: geo.size)) {
                await regenerateIfNeeded(size: geo.size)
            }
        }
    }

    /// Only regenerate when the route, train, size, or appearance meaningfully changes.
    private func signature(size: CGSize) -> String {
        func round5(_ value: Double) -> Int { Int((value * 1e4).rounded()) }
        func tag(_ coords: [CLLocationCoordinate2D]) -> String {
            guard let first = coords.first, let last = coords.last else { return "0" }
            return "\(coords.count):\(round5(first.latitude)),\(round5(first.longitude))-\(round5(last.latitude)),\(round5(last.longitude))"
        }
        let train = trainCoordinate.map { "\(round5($0.latitude)),\(round5($0.longitude))" } ?? "-"
        let w = Int(size.width.rounded()), h = Int(size.height.rounded())
        return "\(tag(fullCoordinates))|\(tag(passedCoordinates))|\(tag(upcomingCoordinates))|s\(segments.count)|t\(train)|cars\(trainFormation?.rawValue ?? 0)|heading\(trainHeading ?? 0)|\(w)x\(h)|\(colorScheme == .dark ? "d" : "l")"
    }

    private func regenerateIfNeeded(size: CGSize) async {
        guard size.width >= 44, size.height >= 44, fullCoordinates.count >= 2 else { return }
        let sig = signature(size: size)
        guard sig != renderedSignature else { return }

        let region = boundingRegion(including: trainCoordinate)
        let uiLine = UIColor(lineColor)
        let scheme = colorScheme

        let rendered = await Self.renderSnapshot(
            region: region,
            size: size,
            full: fullCoordinates,
            passed: passedCoordinates,
            upcoming: upcomingCoordinates,
            connector: connector,
            segments: segments.map { ($0.coordinates, UIColor($0.color), $0.walking) },
            stopPins: stopPins,
            train: trainCoordinate,
            trainHeading: trainHeading,
            trainFormation: trainFormation,
            lineColor: uiLine,
            scheme: scheme
        )

        guard !Task.isCancelled, let rendered else { return }
        image = rendered
        renderedSignature = sig
    }

    private func boundingRegion(including train: CLLocationCoordinate2D?) -> MKCoordinateRegion {
        var coords = fullCoordinates
        if let train { coords.append(train) }
        guard let first = coords.first else {
            return MKCoordinateRegion(
                center: CLLocationCoordinate2D(latitude: 43.65, longitude: -79.38),
                span: MKCoordinateSpan(latitudeDelta: 0.1, longitudeDelta: 0.1)
            )
        }
        var minLat = first.latitude, maxLat = first.latitude
        var minLon = first.longitude, maxLon = first.longitude
        for c in coords {
            minLat = min(minLat, c.latitude); maxLat = max(maxLat, c.latitude)
            minLon = min(minLon, c.longitude); maxLon = max(maxLon, c.longitude)
        }
        return MKCoordinateRegion(
            center: CLLocationCoordinate2D(latitude: (minLat + maxLat) / 2, longitude: (minLon + maxLon) / 2),
            span: MKCoordinateSpan(
                latitudeDelta: max(0.04, (maxLat - minLat) * 1.4),
                longitudeDelta: max(0.04, (maxLon - minLon) * 1.4)
            )
        )
    }

    private static func renderSnapshot(
        region: MKCoordinateRegion,
        size: CGSize,
        full: [CLLocationCoordinate2D],
        passed: [CLLocationCoordinate2D],
        upcoming: [CLLocationCoordinate2D],
        connector: [CLLocationCoordinate2D]?,
        segments: [(coordinates: [CLLocationCoordinate2D], color: UIColor, walking: Bool)],
        stopPins: [StopPin],
        train: CLLocationCoordinate2D?,
        trainHeading: Double?,
        trainFormation: MapTrainFormation?,
        lineColor: UIColor,
        scheme: ColorScheme
    ) async -> UIImage? {
        let options = MKMapSnapshotter.Options()
        options.region = region
        options.size = size
        options.mapType = .mutedStandard
        options.pointOfInterestFilter = .excludingAll
        options.showsBuildings = false
        options.traitCollection = UITraitCollection(userInterfaceStyle: scheme == .dark ? .dark : .light)

        let snapshotter = MKMapSnapshotter(options: options)
        let snapshot: MKMapSnapshotter.Snapshot
        do {
            snapshot = try await snapshotter.start()
        } catch {
            return nil
        }

        let renderer = UIGraphicsImageRenderer(size: snapshot.image.size)
        return renderer.image { ctx in
            snapshot.image.draw(at: .zero)
            let cg = ctx.cgContext

            func stroke(_ coords: [CLLocationCoordinate2D], color: UIColor, width: CGFloat, dash: [CGFloat] = []) {
                guard coords.count >= 2 else { return }
                cg.setStrokeColor(color.cgColor)
                cg.setLineWidth(width)
                cg.setLineJoin(.round)
                cg.setLineCap(.round)
                cg.setLineDash(phase: 0, lengths: dash)
                var started = false
                for c in coords {
                    let p = snapshot.point(for: c)
                    if started { cg.addLine(to: p) } else { cg.move(to: p); started = true }
                }
                cg.strokePath()
                cg.setLineDash(phase: 0, lengths: [])
            }

            // The whole trip route is one solid line; progress shows on the stop dots.
            if !segments.isEmpty {
                let traits = UITraitCollection(userInterfaceStyle: scheme == .dark ? .dark : .light)
                for segment in segments {
                    stroke(segment.coordinates, color: segment.color.resolvedColor(with: traits),
                           width: segment.walking ? 2.5 : 4.5, dash: segment.walking ? [0.5, 5] : [])
                }
            } else if full.count >= 2 {
                stroke(full, color: lineColor, width: 4.5)
            } else {
                stroke(passed, color: lineColor, width: 4.5)
                stroke(upcoming, color: lineColor, width: 4.5)
            }
            if let connector {
                stroke(connector, color: lineColor.withAlphaComponent(0.55), width: 3, dash: [6, 5])
            }

            // Same as the stop spine: white dots on the line, with a line-coloured
            // centre once the train has passed the stop.
            for pin in stopPins {
                let point = snapshot.point(for: pin.coordinate)
                let endpoint = pin.isBoarding || pin.isDestination
                let diameter: CGFloat = endpoint ? 12 : 9
                let rect = CGRect(x: point.x - diameter / 2, y: point.y - diameter / 2, width: diameter, height: diameter)
                cg.setFillColor(UIColor.white.cgColor)
                cg.fillEllipse(in: rect)
                cg.setStrokeColor(lineColor.cgColor)
                cg.setLineWidth(endpoint ? 2.5 : 1.5)
                cg.strokeEllipse(in: rect)
                if pin.passed {
                    let inner: CGFloat = endpoint ? 5 : 4
                    cg.setFillColor(lineColor.cgColor)
                    cg.fillEllipse(in: CGRect(x: point.x - inner / 2, y: point.y - inner / 2, width: inner, height: inner))
                }
            }

            if let train {
                let point = snapshot.point(for: train)
                let halo = CGRect(x: point.x - 18, y: point.y - 18, width: 36, height: 36)
                cg.setFillColor(lineColor.withAlphaComponent(0.2).cgColor)
                cg.fillEllipse(in: halo)
                if let trainFormation {
                    cg.saveGState()
                    cg.translateBy(x: point.x, y: point.y)
                    let rail = ProjectedRail.trip(full, at: train) { snapshot.point(for: $0) }
                    trainFormation.draw(in: cg, heading: (trainHeading ?? 0) * .pi / 180, spacing: 10, project: rail?.point)
                    cg.restoreGState()
                } else if let avatar = UIImage(named: "GOTrainMapTop") {
                    // Match the expanded map's 24 × 64 pt avatar without stretching it.
                    let scale = min(24 / avatar.size.width, 64 / avatar.size.height)
                    let size = CGSize(width: avatar.size.width * scale, height: avatar.size.height * scale)
                    cg.saveGState()
                    cg.setShadow(offset: CGSize(width: 0, height: 1), blur: 4,
                                 color: UIColor.black.withAlphaComponent(0.22).cgColor)
                    cg.translateBy(x: point.x, y: point.y)
                    cg.rotate(by: (trainHeading ?? 0) * .pi / 180)
                    avatar.draw(in: CGRect(x: -size.width / 2, y: -size.height / 2,
                                           width: size.width, height: size.height))
                    cg.restoreGState()
                }
            }
        }
    }
}
