import SwiftUI

struct DeparturesView: View {
    @StateObject private var model: WatchDeparturesModel
    @Environment(\.scenePhase) private var scenePhase

    init(route: WatchRoute) {
        _model = StateObject(wrappedValue: WatchDeparturesModel(route: route))
    }

    var body: some View {
        List {
            switch model.phase {
            case .loading:
                ProgressView("Loading trains")
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
            case .failed(let message):
                VStack(spacing: 6) {
                    Image(systemName: "tram.fill")
                        .font(.title3)
                        .foregroundStyle(.secondary)
                    Text(message)
                        .font(.footnote)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .listRowBackground(Color.clear)
            case .loaded:
                if let next = model.departures.first {
                    NavigationLink {
                        TripDetailView(item: next, route: model.route, timeFormat: model.timeFormat)
                    } label: {
                        NextDepartureCard(item: next, timeFormat: model.timeFormat)
                    }
                    .listRowBackground(Color.clear)
                }
                ForEach(model.departures.dropFirst()) { item in
                    NavigationLink {
                        TripDetailView(item: item, route: model.route, timeFormat: model.timeFormat)
                    } label: {
                        DepartureRow(item: item, timeFormat: model.timeFormat)
                    }
                }
                if let updated = model.lastUpdated {
                    Label(
                        (model.isStale ? "Offline · " : "Updated ") + updated.formattedTransitTime(using: model.timeFormat),
                        systemImage: model.isStale ? "wifi.slash" : "arrow.clockwise"
                    )
                    .font(.caption2)
                    .foregroundStyle(model.isStale ? Color.orange : Color.secondary)
                    .listRowBackground(Color.clear)
                }
                if model.isLimitedToFree {
                    Label("More trains with GO Pro on iPhone", systemImage: "lock.fill")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .listRowBackground(Color.clear)
                }
            }
        }
        .navigationTitle(model.route.shortTitle)
        .navigationBarTitleDisplayMode(.inline)
        .task { await model.refresh() }
        .refreshable { await model.refresh(userInitiated: true) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await model.refresh() } }
        }
    }
}

/// Hero card: the single most important fact on the screen is when the next train leaves.
private struct NextDepartureCard: View {
    let item: WidgetDepartureItem
    let timeFormat: AppSettings.TimeFormat
    /// Always On Display: drop secondary detail so the dimmed screen stays calm and cheap.
    @Environment(\.isLuminanceReduced) private var isLuminanceReduced

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                WatchLineChip(code: item.lineCode)
                if item.isExpress {
                    Text("Express").font(.caption2.weight(.semibold)).foregroundStyle(WatchTheme.accent)
                }
                Spacer(minLength: 0)
            }
            Text(item.departDate.formattedTransitTime(using: timeFormat))
                .font(.system(size: 38, weight: .semibold, design: .rounded))
                .minimumScaleFactor(0.6)
                .lineLimit(1)
            // Re-evaluated once a minute, which also keeps the Always On display cheap.
            TimelineView(.everyMinute) { context in
                Text(item.countdownText(now: context.date))
                    .font(.headline)
                    .foregroundStyle(WatchTheme.accent)
            }
            if !isLuminanceReduced {
                HStack(spacing: 6) {
                    Text(WatchTheme.statusText(item.status, detail: item.statusDetail))
                        .foregroundStyle(WatchTheme.statusColor(item.status))
                    if let platform = item.watchPlatformText {
                        Text("·").foregroundStyle(.secondary)
                        Text(platform).italic(item.isPlatformPredicted)
                    }
                }
                .font(.footnote)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(spokenSummary)
    }

    private var spokenSummary: String {
        var parts = ["Next train", item.lineName, "departs \(item.departDate.formattedTransitTime(using: timeFormat))",
                     item.countdownText(), WatchTheme.statusText(item.status, detail: item.statusDetail)]
        if let platform = item.watchPlatformText { parts.append(platform.replacingOccurrences(of: "Plat ", with: "Platform ")) }
        return parts.joined(separator: ", ")
    }
}

private struct DepartureRow: View {
    let item: WidgetDepartureItem
    let timeFormat: AppSettings.TimeFormat

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack {
                Text(item.departDate.formattedTransitTime(using: timeFormat))
                    .font(.title3.weight(.semibold))
                Spacer(minLength: 4)
                WatchLineChip(code: item.lineCode)
            }
            HStack(spacing: 6) {
                Circle()
                    .fill(WatchTheme.statusColor(item.status))
                    .frame(width: 8, height: 8)
                Text(item.statusDetail ?? item.status.label)
                if let platform = item.watchPlatformText {
                    Text("·").foregroundStyle(.secondary)
                    Text(platform).italic(item.isPlatformPredicted)
                }
            }
            .font(.footnote)
            .foregroundStyle(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            "\(item.lineName), departs \(item.departDate.formattedTransitTime(using: timeFormat)), "
            + WatchTheme.statusText(item.status, detail: item.statusDetail)
        )
    }
}
