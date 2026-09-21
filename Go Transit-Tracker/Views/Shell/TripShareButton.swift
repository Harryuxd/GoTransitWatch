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

    private var previewCard: some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack {
                Label(AppBranding.displayName, systemImage: trip.mode == .bus ? "bus.fill" : "tram.fill")
                    .font(.system(size: 18, weight: .semibold, design: .rounded))
                Spacer()
                Text(trip.lineCode ?? "GO").font(.system(size: 18, weight: .bold, design: .rounded))
            }
            Rectangle().fill(GOLine.find(code: trip.lineCode)?.displayColor ?? Color.green).frame(height: 6)
            Text("\(from.displayName) → \(to.displayName)")
                .font(.system(size: 30, weight: .semibold, design: .rounded)).lineLimit(2)
            Text("\(line) · \(TripShareLink.dateLabel(depart))")
                .font(.system(size: 18, design: .rounded)).foregroundStyle(.secondary)
            HStack(alignment: .firstTextBaseline) {
                Text("\(TripShareLink.timeLabel(depart)) → \(TripShareLink.timeLabel(arrive))")
                    .font(.system(size: 30, weight: .medium, design: .rounded))
                Spacer()
            }
        }
        .padding(32)
        .frame(width: 600, height: 315, alignment: .topLeading)
        .background(Color(.systemBackground))
        .foregroundStyle(.primary)
    }
}
