import WidgetKit
import SwiftUI
import AppIntents
import OSLog

private let widgetLogger = Logger(subsystem: "com.harryuxd.gotransittracker.GoTransitTrackerWidgets", category: "Timeline")

extension WidgetServiceScopeValue: AppEnum {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Service Scope"
    static var caseDisplayRepresentations: [WidgetServiceScopeValue: DisplayRepresentation] = [
        .trainsOnly: "Trains only",
        .includeBuses: "Include buses",
    ]
}

struct StationEntityQuery: EntityStringQuery {
    private var sortedStations: [GOStation] {
        GOStation.all.sorted {
            $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
        }
    }

    func entities(for identifiers: [String]) async throws -> [StationEntity] {
        identifiers.compactMap { identifier in
            GOStation.station(forStopCode: identifier).map(StationEntity.init(station:))
        }
    }

    func entities(matching string: String) async throws -> [StationEntity] {
        let query = string.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return try await suggestedEntities() }
        return sortedStations
            .filter {
                $0.displayName.localizedCaseInsensitiveContains(query) ||
                $0.stopCode.localizedCaseInsensitiveContains(query)
            }
            .map(StationEntity.init(station:))
    }

    func suggestedEntities() async throws -> [StationEntity] {
        sortedStations.map(StationEntity.init(station:))
    }
}

struct StationEntity: AppEntity, Identifiable, Hashable {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "GO Station"
    static var defaultQuery = StationEntityQuery()

    let id: String
    let stopCode: String
    let name: String

    init(station: GOStation) {
        self.id = station.stopCode
        self.stopCode = station.stopCode
        self.name = station.displayName
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(lineSummary)")
    }

    var station: GOStation? {
        GOStation.station(forStopCode: stopCode)
    }

    private var lineSummary: String {
        guard let station else { return stopCode }
        let lines = station.lines.compactMap { GOLine.find(code: $0)?.name }
        return lines.isEmpty ? stopCode : lines.joined(separator: " • ")
    }
}

struct DeparturesWidgetIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Departures"
    static var description = IntentDescription("Show the next GO departures for a selected route.")

    @Parameter(title: "From")
    var fromStation: StationEntity?

    @Parameter(title: "To")
    var toStation: StationEntity?

    @Parameter(title: "Service")
    var serviceScope: WidgetServiceScopeValue?

    init() {
        self.fromStation = nil
        self.toStation = nil
        self.serviceScope = .trainsOnly
    }

    static var parameterSummary: some ParameterSummary {
        Summary("Show \(\.$fromStation) to \(\.$toStation)") {
            \.$serviceScope
        }
    }
}

struct NextDeparturesEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetRouteSnapshot
    let timeFormat: AppSettings.TimeFormat
}

struct NextDeparturesProvider: AppIntentTimelineProvider {
    typealias Entry = NextDeparturesEntry
    typealias Intent = DeparturesWidgetIntent

    func placeholder(in context: Context) -> NextDeparturesEntry {
        let loader = GOTransitWidgetDataLoader()
        return NextDeparturesEntry(
            date: Date(),
            snapshot: loader.placeholderSnapshot(),
            timeFormat: .twelveHour
        )
    }

    func snapshot(for configuration: DeparturesWidgetIntent, in context: Context) async -> NextDeparturesEntry {
        let loader = GOTransitWidgetDataLoader()
        let selection = await effectiveSelection(configuration: configuration, loader: loader)
        let snapshot = await loader.loadSnapshot(selection: selection)
        let timeFormat = loader.timeFormat()
        widgetLogger.info("Snapshot route from=\(selection.fromStation.stopCode, privacy: .public) to=\(selection.toStation.stopCode, privacy: .public) scope=\(selection.serviceScope.rawValue, privacy: .public) departures=\(snapshot.departures.count)")
        return NextDeparturesEntry(date: Date(), snapshot: snapshot, timeFormat: timeFormat)
    }

    func timeline(for configuration: DeparturesWidgetIntent, in context: Context) async -> Timeline<NextDeparturesEntry> {
        let loader = GOTransitWidgetDataLoader()
        let selection = await effectiveSelection(configuration: configuration, loader: loader)
        let snapshot = await loader.loadSnapshot(selection: selection)
        let timeFormat = loader.timeFormat()
        let entry = NextDeparturesEntry(date: Date(), snapshot: snapshot, timeFormat: timeFormat)

        let nextRefresh: Date = {
            guard let nextDeparture = snapshot.departures.first?.departDate else {
                return Date().addingTimeInterval(20 * 60)
            }

            let now = Date()
            let untilDeparture = nextDeparture.timeIntervalSince(now)
            if untilDeparture <= 10 * 60 {
                return now.addingTimeInterval(5 * 60)
            }
            return now.addingTimeInterval(15 * 60)
        }()

        widgetLogger.info("Timeline route from=\(selection.fromStation.stopCode, privacy: .public) to=\(selection.toStation.stopCode, privacy: .public) scope=\(selection.serviceScope.rawValue, privacy: .public) departures=\(snapshot.departures.count) nextRefresh=\(nextRefresh.formatted(date: .omitted, time: .standard), privacy: .public)")

        return Timeline(entries: [entry], policy: .after(nextRefresh))
    }

    private func effectiveSelection(configuration: DeparturesWidgetIntent, loader: GOTransitWidgetDataLoader) async -> WidgetRouteSelection {
        let scope = configuration.serviceScope ?? .trainsOnly
        let defaultSelection = loader.defaultSelection(serviceScope: scope)
        let fromStation = configuration.fromStation?.station ?? defaultSelection.fromStation
        let fallbackTo = defaultSelection.toStation.stopCode == fromStation.stopCode
            ? (GOStation.station(forStopCode: "BP") ?? defaultSelection.toStation)
            : defaultSelection.toStation
        let toStation = configuration.toStation?.station ?? fallbackTo

        if fromStation.stopCode == toStation.stopCode {
            return WidgetRouteSelection(
                fromStation: fromStation,
                toStation: GOStation.station(forStopCode: "BP") ?? defaultSelection.toStation,
                serviceScope: scope
            )
        }

        return WidgetRouteSelection(
            fromStation: fromStation,
            toStation: toStation,
            serviceScope: scope
        )
    }
}

struct NextDeparturesHomeWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: NextDeparturesEntry

    private var rowLimit: Int {
        switch family {
        case .systemSmall: return 1
        case .systemMedium: return 3
        case .systemLarge: return 5
        default: return 2
        }
    }

    private var displayedDepartures: [WidgetDepartureItem] {
        if family == .systemSmall {
            let nextPreferred = entry.snapshot.departures.first(where: { $0.status != .departed })
                ?? entry.snapshot.departures.first
            return nextPreferred.map { [$0] } ?? []
        }
        return Array(entry.snapshot.departures.prefix(rowLimit))
    }

    private var gradientAccent: Color {
        let lineCode = displayedDepartures.first?.lineCode ?? entry.snapshot.departures.first?.lineCode
        return Color(hex: GOLine.find(code: lineCode)?.color ?? "#00853F")
    }

    var body: some View {
        if entry.snapshot.lockState == .premiumRequired {
            WidgetPremiumLockedView(entry: entry)
        } else {
        VStack(alignment: .leading, spacing: family == .systemMedium ? 6 : 10) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    if family == .systemSmall {
                        HStack(spacing: 5) {
                            Text(compactStationName(entry.snapshot.selection.fromStation))
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                            Text(compactStationName(entry.snapshot.selection.toStation))
                        }
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .foregroundStyle(.white)
                    } else {
                        Text("Next train from")
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.78))

                        HStack(spacing: 6) {
                            Text(entry.snapshot.selection.fromStation.displayName)
                            Image(systemName: "chevron.right")
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                            Text(entry.snapshot.selection.toStation.displayName)
                        }
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                        .foregroundStyle(.white)
                    }
                }
                Spacer(minLength: 8)
                if family != .systemSmall {
                    Text(relativeUpdateText(entry.snapshot.lastUpdated))
                        .font(.system(size: 10, weight: .medium, design: .rounded))
                        .foregroundStyle(.white.opacity(0.72))
                }
            }

            if displayedDepartures.isEmpty {
                Spacer()
                Text("No upcoming departures")
                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.78))
                Spacer()
            } else if family == .systemSmall, let departure = displayedDepartures.first {
                Spacer(minLength: 0)
                SmallWidgetDepartureView(entry: entry, departure: departure)
                Spacer(minLength: 0)
            } else {
                VStack(spacing: family == .systemMedium ? 1 : 3) {
                    ForEach(displayedDepartures) { departure in
                        HomeDepartureRow(entry: entry, departure: departure)
                    }
                }
                if let lastDeparture = displayedDepartures.last, lastDeparture.isLastTrainToday {
                    Text("Last train today")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(0.72))
                        .padding(.top, 4)
                }
            }
        }
        .padding(
            family == .systemLarge ? 16 : (family == .systemSmall ? 8 : 14)
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .containerBackground(for: .widget) {
            LinearGradient(
                colors: [
                    Color.black,
                    gradientAccent,
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .widgetURL(SharedDefaults.widgetRouteURL(
            from: entry.snapshot.selection.fromStation.stopCode,
            to: entry.snapshot.selection.toStation.stopCode
        ))
        }
    }

    private func relativeUpdateText(_ date: Date) -> String {
        let seconds = max(0, Int(Date().timeIntervalSince(date)))
        if seconds < 60 { return "Now" }
        return "\(max(1, seconds / 60))m"
    }
    private func compactStationName(_ station: GOStation) -> String {
        station.name
            .replacingOccurrences(of: " Station", with: "")
            .replacingOccurrences(of: " Innovation District", with: "")
            .replacingOccurrences(of: " GO", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

struct SmallWidgetDepartureView: View {
    let entry: NextDeparturesEntry
    let departure: WidgetDepartureItem

    private var isDeparted: Bool {
        departure.status == .departed
    }

    private var statusColor: Color {
        switch departure.status {
        case .onTime, .scheduled, .boarding:
            return .white.opacity(0.72)
        default:
            return departure.status.color
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(departure.departDate.formattedTransitTime(using: entry.timeFormat))
                    .font(.system(size: 24, weight: .black, design: .rounded))
                    .foregroundStyle(isDeparted ? .white.opacity(0.55) : .white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)

                Text(statusText)
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(statusColor)
                    .lineLimit(1)
            }

            VStack(alignment: .leading, spacing: 5) {
                if let badgeText = departure.badgeText {
                    Text(badgeText)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white.opacity(departure.usesPlatformPlaceholder ? 0.58 : 1))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .overlay(
                            Capsule()
                                .stroke(Color.white.opacity(departure.usesPlatformPlaceholder ? 0.4 : 0.75), lineWidth: 1)
                        )
                        .lineLimit(1)
                }
                if departure.isExpress {
                    Text("Express")
                        .font(.system(size: 10, weight: .bold, design: .rounded))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Color.white.opacity(0.16))
                        .clipShape(Capsule())
                        .lineLimit(1)
                }
            }

            if departure.isLastTrainToday {
                Text("Last train today")
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.72))
                    .lineLimit(1)
            }
        }
        .opacity(isDeparted ? 0.68 : 1)
    }

    private var statusText: String {
        if let detail = departure.statusDetail, !detail.isEmpty {
            return "\(departure.status.label) \(detail)"
        }
        return departure.status.label
    }
}

struct HomeDepartureRow: View {
    @Environment(\.widgetFamily) private var family
    let entry: NextDeparturesEntry
    let departure: WidgetDepartureItem

    private var lineColor: Color {
        Color(hex: GOLine.find(code: departure.lineCode)?.color ?? "#00853F")
    }

    private var isDeparted: Bool {
        departure.status == .departed
    }

    var body: some View {
        Group {
            if family == .systemMedium {
                HStack(alignment: .center, spacing: 6) {
                    Text(departure.departDate.formattedTransitTime(using: entry.timeFormat))
                        .font(.system(size: 14, weight: .black, design: .rounded))
                        .foregroundStyle(isDeparted ? .white.opacity(0.55) : .white)

                    HStack(alignment: .center, spacing: 4) {
                        dottedDivider
                        Text(statusText)
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .lineLimit(1)
                            .foregroundStyle(statusColor)
                            .fixedSize(horizontal: true, vertical: false)
                        dottedDivider
                    }
                    .frame(maxWidth: .infinity)

                    Group {
                        VStack(alignment: .trailing, spacing: 3) {
                            if let badgeText = departure.badgeText {
                                Text(badgeText)
                                    .font(.system(size: 14, weight: .bold, design: .rounded))
                                    .foregroundStyle(.white.opacity(departure.usesPlatformPlaceholder ? 0.58 : 1))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .overlay(
                                        Capsule()
                                            .stroke(Color.white.opacity(departure.usesPlatformPlaceholder ? 0.4 : 0.75), lineWidth: 1)
                                    )
                                    .lineLimit(1)
                            }
                            if departure.isExpress {
                                Text("Express")
                                    .font(.system(size: 10, weight: .bold, design: .rounded))
                                    .foregroundStyle(.white)
                                    .lineLimit(1)
                            }
                        }
                    }
                    .frame(width: 96, alignment: .trailing)
                }
            } else {
                HStack(alignment: .center, spacing: 12) {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(departure.departDate.formattedTransitTime(using: entry.timeFormat))
                            .font(.system(size: 14, weight: .black, design: .rounded))
                            .foregroundStyle(isDeparted ? .white.opacity(0.55) : .white)
                        Text(statusText)
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .lineLimit(1)
                            .foregroundStyle(statusColor)
                    }

                    dottedDivider
                        .frame(maxWidth: .infinity)

                    VStack(alignment: .trailing, spacing: 2) {
                        if let badgeText = departure.badgeText {
                            Text(badgeText)
                                .font(.system(size: 14, weight: .bold, design: .rounded))
                                .foregroundStyle(.white.opacity(departure.usesPlatformPlaceholder ? 0.58 : 1))
                                .padding(.horizontal, 8)
                                .padding(.vertical, 3)
                                .overlay(
                                    Capsule()
                                        .stroke(Color.white.opacity(departure.usesPlatformPlaceholder ? 0.4 : 0.75), lineWidth: 1)
                                )
                                .lineLimit(1)
                        }
                        if departure.isExpress {
                            Text("Express")
                                .font(.system(size: 10, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.vertical, 7)
        .opacity(isDeparted ? 0.68 : 1)
    }

    private var dottedDivider: some View {
        Canvas { context, size in
            let dash: CGFloat = 3
            let gap: CGFloat = 3
            var x: CGFloat = 0

            while x < size.width {
                let rect = CGRect(x: x, y: (size.height - 1) / 2, width: dash, height: 1)
                context.fill(Path(roundedRect: rect, cornerRadius: 0.5), with: .color(.white.opacity(0.22)))
                x += dash + gap
            }
        }
        .frame(maxWidth: .infinity, minHeight: 1, maxHeight: 1)
    }

    private var departureSecondaryText: String? {
        guard departure.mode == .train else { return departure.lineName }
        return nil
    }

    private var statusText: String {
        if let detail = departure.statusDetail, !detail.isEmpty {
            return "\(departure.status.label) \(detail)"
        }
        return departure.status.label
    }

    private var statusColor: Color {
        switch departure.status {
        case .onTime, .scheduled, .boarding:
            return .white
        default:
            return departure.status.color
        }
    }
}

struct NextDeparturesLockScreenView: View {
    let entry: NextDeparturesEntry

    var body: some View {
        Group {
            if entry.snapshot.lockState == .premiumRequired {
                LockScreenPremiumLockedView()
            } else if let departure = entry.snapshot.departures.first {
                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.snapshot.selection.routeLabel)
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .lineLimit(1)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(departure.departDate.formattedTransitTime(using: entry.timeFormat))
                            .font(.system(size: 18, weight: .black, design: .rounded))
                        Text(lockScreenStatusText(for: departure))
                            .font(.system(size: 11, weight: .semibold, design: .rounded))
                            .foregroundStyle(departure.status.color)
                            .lineLimit(1)
                    }
                    if let badgeText = departure.badgeText {
                        Text(badgeText)
                            .font(.system(size: 11, weight: .bold, design: .rounded))
                            .foregroundStyle(departure.usesPlatformPlaceholder ? Color.secondary.opacity(0.72) : Color.secondary)
                            .lineLimit(1)
                    }
                    if departure.isExpress {
                        Text("Express")
                            .font(.system(size: 10, weight: .bold, design: .rounded))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    if departure.isLastTrainToday {
                        Text("Last train today")
                            .font(.system(size: 10, weight: .semibold, design: .rounded))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    Text(entry.snapshot.selection.routeLabel)
                        .font(.system(size: 12, weight: .bold, design: .rounded))
                        .lineLimit(1)
                    Text("No upcoming departures")
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)
                }
            }
        }
        .containerBackground(for: .widget) {
            Color.clear
        }
        .widgetURL(widgetURL)
    }

    private var widgetURL: URL? {
        if entry.snapshot.lockState == .premiumRequired {
            return SharedDefaults.paywallURL(source: .lockedWidget)
        }
        return SharedDefaults.widgetRouteURL(
            from: entry.snapshot.selection.fromStation.stopCode,
            to: entry.snapshot.selection.toStation.stopCode
        )
    }

    private func lockScreenStatusText(for departure: WidgetDepartureItem) -> String {
        if let detail = departure.statusDetail, !detail.isEmpty {
            return "\(departure.status.label) \(detail)"
        }
        return departure.status.label
    }
}

struct WidgetPremiumLockedView: View {
    @Environment(\.widgetFamily) private var family
    let entry: NextDeparturesEntry

    var body: some View {
        VStack(alignment: .leading, spacing: family == .systemSmall ? 6 : 12) {
            HStack {
                Text("GO Rider Pro")
                    .font(.system(size: family == .systemSmall ? 11 : 12, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.8))
                Spacer()
                Image(systemName: "lock.fill")
                    .foregroundStyle(.white.opacity(0.9))
            }

            if family == .systemSmall {
                VStack(alignment: .leading, spacing: 5) {
                    Image("Gotrain3d")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 50, height: 30)
                        .frame(maxWidth: .infinity, alignment: .center)

                    VStack(alignment: .leading, spacing: 3) {
                        Text("Unlock widgets")
                            .font(.system(size: 12, weight: .black, design: .rounded))
                            .foregroundStyle(.white)
                        Text("Start your 1-month free trial in the app.")
                            .font(.system(size: 9, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.76))
                            .lineLimit(2)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            } else {
                HStack(alignment: .center, spacing: 12) {
                    Image("Gotrain3d")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 92, height: 56)

                    VStack(alignment: .leading, spacing: 4) {
                        Text("Unlock widgets")
                            .font(.system(size: 18, weight: .black, design: .rounded))
                            .foregroundStyle(.white)
                        Text("Start your 1-month free trial in the app.")
                            .font(.system(size: 12, weight: .semibold, design: .rounded))
                            .foregroundStyle(.white.opacity(0.76))
                            .lineLimit(3)
                    }
                }
            }

            if family != .systemSmall {
                Spacer(minLength: 0)
            }
        }
        .padding(family == .systemSmall ? 10 : 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .containerBackground(for: .widget) {
            LinearGradient(
                colors: [Color.black, Color(hex: "#00853F")],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        }
        .widgetURL(SharedDefaults.paywallURL(source: .lockedWidget))
    }
}

struct LockScreenPremiumLockedView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("GO Rider Pro")
                .font(.system(size: 12, weight: .bold, design: .rounded))
            Text("Unlock widgets")
                .font(.system(size: 14, weight: .black, design: .rounded))
            Text("1 month free")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .foregroundStyle(.secondary)
        }
    }
}

struct NextDeparturesWidget: Widget {
    let kind = "NextDeparturesWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: DeparturesWidgetIntent.self, provider: NextDeparturesProvider()) { entry in
            NextDeparturesHomeWidgetView(entry: entry)
        }
        .configurationDisplayName("GO Departures Pro")
        .description("Requires GO Rider Pro to show live departures, platform, and status.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct NextDeparturesLockScreenWidget: Widget {
    let kind = "NextDeparturesLockScreenWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: DeparturesWidgetIntent.self, provider: NextDeparturesProvider()) { entry in
            NextDeparturesLockScreenView(entry: entry)
        }
        .configurationDisplayName("GO Lock Screen Pro")
        .description("Requires GO Rider Pro to show a live departure on your Lock Screen.")
        .supportedFamilies([.accessoryRectangular])
        .contentMarginsDisabled()
    }
}

@main
struct GoTransitTrackerWidgetsBundle: WidgetBundle {
    var body: some Widget {
        NextDeparturesWidget()
        NextDeparturesLockScreenWidget()
        TripReminderLiveActivityWidget()
    }
}
