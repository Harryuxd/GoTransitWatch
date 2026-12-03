import SwiftUI

/// Bundled, attributed photographs keyed by passenger station code. No network fetch on sheet open.
struct StationPhoto: Decodable {
    let asset: String
    let creator: String
    let location: String
    let source: URL
    let licence: String
    let licenceURL: URL
    var alignment: Alignment { .center }

    private static let catalogue: [String: StationPhoto] = {
        guard let url = Bundle.main.url(forResource: "StationPhotos", withExtension: "json"),
              let data = try? Data(contentsOf: url),
              let photos = try? JSONDecoder().decode([String: StationPhoto].self, from: data) else { return [:] }
        return photos
    }()

    static func photo(for code: String) -> StationPhoto? {
        let canonical = GOStation.canonicalStopCode(for: code) ?? code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        return catalogue[canonical]
    }
}

struct StationPhotoHero: View {
    let title: String
    let address: String?
    let photo: StationPhoto?
    let background: Color
    let openMaps: () -> Void
    @ScaledMetric(relativeTo: .largeTitle) private var height: CGFloat = 320
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack(alignment: .bottom) {
            if let photo {
                ZStack {
                    GeometryReader { geometry in
                        Image(photo.asset)
                            .resizable()
                            .scaledToFill()
                            .frame(width: geometry.size.width, height: geometry.size.height, alignment: photo.alignment)
                            .clipped()
                    }
                    .accessibilityHidden(true)
                    if colorScheme == .light {
                        // Keep the title readable without darkening the area that fades into white.
                        LinearGradient(stops: [
                            .init(color: .clear, location: 0.15),
                            .init(color: .black.opacity(0.50), location: 0.48),
                            .init(color: .black.opacity(0.55), location: 0.70),
                            .init(color: .clear, location: 0.94),
                        ], startPoint: .top, endPoint: .bottom)
                    } else {
                        LinearGradient(stops: [.init(color: .clear, location: 0.3), .init(color: .black.opacity(0.65), location: 0.82), .init(color: .black.opacity(0.5), location: 1)], startPoint: .top, endPoint: .bottom)
                    }
                }
                .mask {
                    if colorScheme == .light {
                        // An eased alpha fade avoids a bright white overlay and a hard grey seam.
                        LinearGradient(stops: (0...16).map { index in
                            let progress = Double(index) / 16
                            return Gradient.Stop(color: .black.opacity((1 + cos(progress * .pi)) / 2),
                                                 location: 0.70 + 0.30 * progress)
                        }, startPoint: .top, endPoint: .bottom)
                    } else {
                        LinearGradient(stops: [.init(color: .black, location: 0.74), .init(color: .black.opacity(0.98), location: 0.88), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom)
                    }
                }
            }
            VStack(spacing: 8) {
                Text(title)
                    .font(.largeTitle.bold())
                    .multilineTextAlignment(.center)
                    .accessibilityAddTraits(.isHeader)
                Button(action: openMaps) {
                    if let address { Text(address).multilineTextAlignment(.center) }
                    else { Label("Open in Maps", systemImage: "map") }
                }
                .font(.subheadline)
                .buttonStyle(.plain)
                .accessibilityHint("Opens this station in Maps")
            }
            .foregroundStyle(photo == nil ? ShellTheme.primaryText : .white)
            .shadow(color: photo == nil ? .clear : .black.opacity(0.4), radius: 8, y: 2)
            .padding(.horizontal, 26)
            .padding(.top, 84)
            .padding(.bottom, photo == nil ? 20 : colorScheme == .light ? 100 : 44)
        }
        .frame(minHeight: photo == nil ? 180 : height)
        .background(background)
    }
}

extension View {
    func stationPhotoCard() -> some View {
        frame(maxWidth: .infinity, alignment: .leading)
            .background(ShellTheme.cardBackground, in: RoundedRectangle(cornerRadius: ShellTheme.cardRadius, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: ShellTheme.cardRadius, style: .continuous)
                    .stroke(ShellTheme.cardBorder, lineWidth: 1)
            }
    }
}

enum StationPhotoTrainCount {
    static func text(_ count: Int, locale: Locale = .current) -> String {
        String(localized: "\(count) trains", locale: locale, comment: "Count of observed train services, with singular/plural rules")
    }
}

struct StationPhotoDistribution: View {
    let destinationName: String
    let totals: StationEventPerformance.Totals
    @Environment(\.locale) private var locale

    private var countedTitle: AttributedString {
        var title = AttributedString(StationPhotoTrainCount.text(totals.count, locale: locale))
        title.font = .title3.bold()
        let number = totals.count.formatted(.number.locale(locale))
        if let range = title.range(of: number) ?? title.range(of: String(totals.count)) {
            title[range].font = .largeTitle.bold()
        }
        return title
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("Towards \(destinationName)").font(.title3.bold())
                    Spacer(minLength: 8)
                    Text(countedTitle)
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("Towards \(destinationName)").font(.title3.bold())
                    Text(countedTitle)
                }
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            if totals.count > 0 {
                GeometryReader { geometry in
                    HStack(spacing: 2) {
                        ForEach(Array(buckets.enumerated()), id: \.offset) { _, item in
                            if item.1 > 0 {
                                Capsule().fill(item.2).frame(width: max(0, (geometry.size.width - 6) * CGFloat(item.1) / CGFloat(totals.count)))
                            }
                        }
                    }
                }.frame(height: 8).accessibilityHidden(true)
                ForEach(Array(buckets.enumerated()), id: \.offset) { _, item in
                    HStack {
                        Capsule().fill(item.2).frame(width: 3, height: 18)
                        Text(item.0)
                        Spacer(minLength: 8)
                        Text(Double(item.1) / Double(totals.count), format: .percent.precision(.fractionLength(0))).bold()
                        Text(item.1, format: .number).foregroundStyle(ShellTheme.secondaryText).frame(minWidth: 26, alignment: .trailing)
                    }.font(.subheadline).accessibilityElement(children: .combine)
                }
            } else {
                Text("No confirmed events in this period")
                    .font(.subheadline).foregroundStyle(ShellTheme.secondaryText)
            }
        }
    }
    private var buckets: [(String, Int, Color)] {
        [(String(localized: "On time", comment: "Station events less than three minutes late"), totals.onTime, .green),
         (String(localized: "3–14 min late", comment: "Station event delay bucket"), totals.late, .orange),
         (String(localized: "15+ min late", comment: "Station event delay bucket"), totals.veryLate, .red),
         (String(localized: "Confirmed cancelled", comment: "Only explicitly confirmed cancellations are counted"), totals.cancelled, .gray)]
    }
}

struct StationPhotoStatistics: View {
    let snapshot: StationEventPerformance?
    @State private var periodID = "today"
    @Environment(\.dynamicTypeSize) private var typeSize
    private var periodPicker: some View {
        Picker("Performance period", selection: $periodID) {
            Text("Today").tag("today")
            Text("Yesterday").tag("yesterday")
            Text("7 days").tag("7days")
            Text("30 days").tag("30days")
        }
    }
    private var period: StationDirectionalPerformance.Period? {
        snapshot?.directional?.periods.first { $0.id == periodID }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Performance").font(.title2.bold()).accessibilityAddTraits(.isHeader)
            if let directional = snapshot?.directional, directional.version == 1, directional.updatedAt != nil, let period {
                VStack(alignment: .leading, spacing: 24) {
                    if typeSize.isAccessibilitySize { periodPicker.pickerStyle(.menu) }
                    else { periodPicker.pickerStyle(.segmented) }
                    if period.directions.isEmpty {
                        Text("No observed trains with a confirmed destination in this period")
                            .font(.subheadline).foregroundStyle(ShellTheme.secondaryText)
                    }
                    ForEach(period.directions) { direction in
                        let name = GOStation.station(forStopCode: direction.destinationCode)?.routeHeadlineName ?? direction.destinationName
                        StationPhotoDistribution(destinationName: name, totals: direction.totals)
                    }
                    Text("Based on observed trains; some services may be missing.")
                        .font(.caption).foregroundStyle(ShellTheme.secondaryText)
                    if let raw = directional.updatedAt, let date = StationEventPerformance.date(raw) {
                        (Text("Updated ") + Text(date, style: .relative))
                            .font(.caption).foregroundStyle(ShellTheme.secondaryText)
                    }
                }.padding(20).stationPhotoCard()
            } else {
                Text("Station performance is temporarily unavailable")
                    .font(.subheadline).foregroundStyle(ShellTheme.secondaryText)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(20).stationPhotoCard()
            }
        }
        .accessibilityIdentifier("station.directionalPerformance")
    }
}
