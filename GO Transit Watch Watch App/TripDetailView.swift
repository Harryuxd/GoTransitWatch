import SwiftUI

struct TripDetailView: View {
    let item: WidgetDepartureItem
    let route: WatchRoute
    let timeFormat: AppSettings.TimeFormat

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    WatchLineChip(code: item.lineCode)
                    Text(item.lineName).font(.headline).lineLimit(1)
                }
                Text("\(route.fromName) → \(route.toName)")
                    .font(.footnote)
                    .foregroundStyle(.secondary)

                detailRow("Departs", item.departDate.formattedTransitTime(using: timeFormat))
                if let arrival = item.arrivalDate {
                    detailRow("Arrives", arrival.formattedTransitTime(using: timeFormat))
                }
                if let duration = item.durationText {
                    detailRow("Trip", duration)
                }
                if let platform = item.watchPlatformText {
                    detailRow("Platform", platform.replacingOccurrences(of: "Plat ", with: "")
                              + (item.isPlatformPredicted ? " (scheduled)" : ""))
                }
                HStack {
                    Text("Status").foregroundStyle(.secondary)
                    Spacer()
                    Text(WatchTheme.statusText(item.status, detail: item.statusDetail))
                        .foregroundStyle(WatchTheme.statusColor(item.status))
                }
                .font(.body)
                if item.isLastTrainToday {
                    Label("Last train today", systemImage: "moon.stars.fill")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.orange)
                }
                if let number = item.tripNumber, !number.isEmpty {
                    Text("Train \(number)").font(.caption2).foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 4)
        }
        .navigationTitle("Trip")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func detailRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value).fontWeight(.semibold)
        }
        .font(.body)
        .accessibilityElement(children: .combine)
    }
}
