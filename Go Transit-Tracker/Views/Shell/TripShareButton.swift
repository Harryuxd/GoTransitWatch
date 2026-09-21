import SwiftUI

/// The attachment is a URL. The rendered card is preview metadata, not a second photo attachment.
struct TripShareButton<Content: View>: View {
    let trip: GoViewModel.GoTrip
    let from: GOStation
    let to: GOStation
    let depart: Date
    let arrive: Date
    @ViewBuilder let label: () -> Content
    @State private var previewImage: Image?

    private var url: URL { TripShareLink.url(from: from, to: to, trip: trip, depart: depart, arrive: arrive) }
    private var title: String { "\(from.displayName) → \(to.displayName)" }
    private var line: String { trip.lineName ?? GOLine.find(code: trip.lineCode)?.name ?? (trip.mode == .bus ? "GO Bus" : "GO Train") }
    private var summary: String {
        "\(title)\n\(line) · \(TripShareLink.dateLabel(depart))\nDeparture \(TripShareLink.timeLabel(depart)) · Arrival \(TripShareLink.timeLabel(arrive)) (Toronto time)"
    }

    var body: some View {
        ShareLink(item: url, subject: Text(title), message: Text(summary),
                  preview: SharePreview(title, image: previewImage ?? Image(systemName: "tram.fill")), label: label)
            .accessibilityLabel("Share trip")
            .task(id: url) {
                let renderer = ImageRenderer(content: previewCard.environment(\.colorScheme, .light))
                renderer.scale = 2
                if let image = renderer.uiImage { previewImage = Image(uiImage: image) }
            }
    }

    // Match the Lock Screen Live Activity: ink surface, centered brand,
    // opposing station/clock columns, dotted route, and flush lime footer.
    private let previewInk = Color(hex: "#231F20")
    private let previewLime = Color(hex: "#B6DC79")

    private var previewCard: some View {
        VStack(spacing: 0) {
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    Image("GO_Transit_white")
                        .resizable().scaledToFit().frame(width: 28, height: 14)
                    Text(AppBranding.displayName)
                        .font(.system(size: 14, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.58))
                }
                .padding(.top, 28)

                Text(line + (trip.tripNumber.map { " · " + $0 } ?? ""))
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white.opacity(0.58))
                    .padding(.top, 18)

                HStack(alignment: .top, spacing: 12) {
                    previewStation(code: from.stopCode, name: from.displayName, date: depart, isDestination: false)
                    VStack(spacing: 10) {
                        HStack(spacing: 5) {
                            ForEach(0..<4) { _ in Circle().fill(.white.opacity(0.35)).frame(width: 3, height: 3) }
                            Image(systemName: trip.mode == .bus ? "bus.fill" : "tram.fill")
                                .font(.system(size: 18, weight: .semibold))
                            ForEach(0..<4) { _ in Circle().fill(.white.opacity(0.35)).frame(width: 3, height: 3) }
                        }
                        Text("\(max(1, Int(arrive.timeIntervalSince(depart) / 60))) min")
                            .font(.system(size: 12, weight: .medium))
                            .foregroundStyle(.white.opacity(0.58))
                    }
                    .padding(.top, 5)
                    .frame(width: 104)
                    previewStation(code: to.stopCode, name: to.displayName, date: arrive, isDestination: true)
                }
                .padding(.top, 24)
                .padding(.horizontal, 28)

                Spacer(minLength: 8)
                Text(TripShareLink.dateLabel(depart) + " · Toronto time")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(.white.opacity(0.58))
                    .padding(.bottom, 20)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .leading) {
                Rectangle().fill(GOLine.find(code: trip.lineCode)?.displayColor ?? previewLime).frame(width: 6)
            }

            HStack {
                VStack(alignment: .leading, spacing: 5) {
                    Text("Shared trip").font(.system(size: 22, weight: .bold))
                    Text("Open for departure updates").font(.system(size: 13, weight: .medium))
                }
                Spacer()
                Image(systemName: "arrow.up.right").font(.system(size: 22, weight: .semibold))
            }
            .padding(.horizontal, 28)
            .frame(height: 78)
            .foregroundStyle(previewInk)
            .background(previewLime)
        }
        .frame(width: 600, height: 315)
        .background(previewInk)
        .foregroundStyle(.white)
    }

    private func previewStation(code: String, name: String, date: Date, isDestination: Bool) -> some View {
        VStack(alignment: isDestination ? .trailing : .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if !isDestination { Text(code.uppercased()).fontWeight(.semibold) }
                Text(TripShareLink.timeLabel(date)).fontWeight(.medium).monospacedDigit()
                if isDestination { Text(code.uppercased()).fontWeight(.semibold) }
            }
            .font(.system(size: code.count > 3 ? 19 : 23))
            .lineLimit(1)
            Text(name.replacingOccurrences(of: " GO", with: ""))
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(.white.opacity(0.58))
                .lineLimit(2)
            if isDestination && TripShareLink.dateLabel(depart) != TripShareLink.dateLabel(arrive) {
                Text(TripShareLink.dateLabel(arrive))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(0.58))
            }
        }
        .frame(maxWidth: .infinity, alignment: isDestination ? .trailing : .leading)
    }
}
