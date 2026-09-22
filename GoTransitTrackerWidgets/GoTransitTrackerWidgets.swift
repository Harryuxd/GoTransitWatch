import WidgetKit
import SwiftUI
import AppIntents
import OSLog

private let widgetLogger = Logger(subsystem: "com.harryuxd.gotransittracker.GoTransitTrackerWidgets", category: "Timeline")

struct StationEntityQuery: EntityStringQuery {
    private var sortedStations: [GOStation] {
        StationCatalog.shared.stations.sorted {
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

    init() {
        self.fromStation = nil
        self.toStation = nil
    }

    static var parameterSummary: some ParameterSummary {
        Summary("Show \(\.$fromStation) to \(\.$toStation)")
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
        let scope = WidgetServiceScopeValue.trainsOnly
        let defaultSelection = loader.defaultSelection(serviceScope: scope)
        let fromStation = configuration.fromStation?.station ?? defaultSelection.fromStation
        let fallbackTo = defaultSelection.toStation.stopCode == fromStation.stopCode
            ? (GOStation.station(forStopCode: "BR") ?? defaultSelection.toStation)
            : defaultSelection.toStation
        let toStation = configuration.toStation?.station ?? fallbackTo

        if fromStation.stopCode == toStation.stopCode {
            return WidgetRouteSelection(
                fromStation: fromStation,
                toStation: GOStation.station(forStopCode: "BR") ?? defaultSelection.toStation,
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

    private var lineAccent: Color {
        let lineCode = displayedDepartures.first?.lineCode ?? entry.snapshot.departures.first?.lineCode
        return Color(hex: GOLine.find(code: lineCode)?.color ?? "#00853F")
    }

    private var lime: Color { Color("WidgetLime") }
    private var ink: Color { Color("WidgetInk") }

    var body: some View {
        if entry.snapshot.lockState == .premiumRequired {
            WidgetPremiumLockedView(entry: entry)
        } else {
            VStack(alignment: .leading, spacing: family == .systemSmall ? 8 : 12) {
                widgetRouteHeader

                if displayedDepartures.isEmpty {
                    Spacer(minLength: 0)
                    Text("No upcoming departures")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.58))
                    Spacer(minLength: 0)
                } else if family == .systemSmall, let departure = displayedDepartures.first {
                    Spacer(minLength: 0)
                    WidgetFlightyHeroDeparture(entry: entry, departure: departure, lime: lime)
                    Spacer(minLength: 0)
                } else {
                    VStack(spacing: family == .systemMedium ? 6 : 8) {
                        ForEach(displayedDepartures) { departure in
                            WidgetFlightyDepartureRow(entry: entry, departure: departure, lime: lime)
                        }
                    }
                }
            }
            .padding(family == .systemLarge ? 16 : (family == .systemSmall ? 12 : 14))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .containerBackground(for: .widget) {
                ZStack {
                    ink
                    RadialGradient(
                        colors: [lineAccent.opacity(0.4), .clear],
                        center: .topTrailing,
                        startRadius: 4,
                        endRadius: 160
                    )
                }
            }
            .widgetURL(SharedDefaults.widgetRouteURL(
                from: entry.snapshot.selection.fromStation.stopCode,
                to: entry.snapshot.selection.toStation.stopCode
            ))
        }
    }

    private var widgetRouteHeader: some View {
        let from = entry.snapshot.selection.fromStation
        let to = entry.snapshot.selection.toStation
        return HStack(alignment: .center, spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(from.stopCode.uppercased())
                    .font(.system(size: family == .systemSmall ? 18 : 22, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text(compactStationName(from))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
            }

            VStack(spacing: 4) {
                HStack(spacing: 4) {
                    WidgetDottedRule()
                    Image(systemName: "tram.fill")
                        .font(.system(size: 10, weight: .bold))
                        .foregroundStyle(.white.opacity(0.55))
                    WidgetDottedRule()
                }
                if family != .systemSmall {
                    Text(relativeUpdateText(entry.snapshot.lastUpdated))
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(lime)
                }
            }
            .frame(maxWidth: .infinity)

            VStack(alignment: .trailing, spacing: 2) {
                Text(to.stopCode.uppercased())
                    .font(.system(size: family == .systemSmall ? 18 : 22, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text(compactStationName(to))
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
            }
        }
    }

    private func relativeUpdateText(_ date: Date) -> String {
        let seconds = max(0, Int(Date().timeIntervalSince(date)))
        if seconds < 60 { return "Updated now" }
        return "Updated \(max(1, seconds / 60))m ago"
    }

    private func compactStationName(_ station: GOStation) -> String {
        station.name
            .replacingOccurrences(of: " Station", with: "")
            .replacingOccurrences(of: " Innovation District", with: "")
            .replacingOccurrences(of: " GO", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

private struct WidgetDottedRule: View {
    var body: some View {
        Canvas { context, size in
            let dash: CGFloat = 3
            let gap: CGFloat = 3
            var x: CGFloat = 0
            while x < size.width {
                let rect = CGRect(x: x, y: (size.height - 1) / 2, width: dash, height: 1)
                context.fill(Path(roundedRect: rect, cornerRadius: 0.5), with: .color(.white.opacity(0.35)))
                x += dash + gap
            }
        }
        .frame(maxWidth: .infinity, minHeight: 1, maxHeight: 1)
    }
}

private struct WidgetFlightyHeroDeparture: View {
    let entry: NextDeparturesEntry
    let departure: WidgetDepartureItem
    let lime: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(departure.departDate.formattedTransitTime(using: entry.timeFormat))
                .font(.system(size: 28, weight: .black, design: .rounded))
                .foregroundStyle(lime)
                .monospacedDigit()

            Text(statusText)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.7))

            if let badgeText = departure.badgeText {
                Text(badgeText)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Color.black.opacity(0.88))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color("BadgeYellow"), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
        }
    }

    private var statusText: String {
        if let detail = departure.statusDetail, !detail.isEmpty {
            return "\(departure.status.label) · \(detail)"
        }
        return departure.status.label
    }
}

private struct WidgetFlightyDepartureRow: View {
    let entry: NextDeparturesEntry
    let departure: WidgetDepartureItem
    let lime: Color

    private var isDeparted: Bool { departure.status == .departed }

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            Text(departure.departDate.formattedTransitTime(using: entry.timeFormat))
                .font(.system(size: 16, weight: .black, design: .rounded))
                .foregroundStyle(isDeparted ? .white.opacity(0.45) : lime)
                .monospacedDigit()
                .frame(width: 64, alignment: .leading)

            Text(statusText)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.white.opacity(0.7))
                .lineLimit(1)

            Spacer(minLength: 4)

            if let badgeText = departure.badgeText {
                Text(badgeText)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(Color.black.opacity(0.88))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color("BadgeYellow"), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    .opacity(departure.usesPlatformPlaceholder ? 0.55 : 1)
            }
        }
        .opacity(isDeparted ? 0.65 : 1)
    }

    private var statusText: String {
        if let detail = departure.statusDetail, !detail.isEmpty {
            return "\(departure.status.label) · \(detail)"
        }
        return departure.status.label
    }
}

struct SmallWidgetDepartureView: View {
    let entry: NextDeparturesEntry
    let departure: WidgetDepartureItem

    var body: some View {
        WidgetFlightyHeroDeparture(entry: entry, departure: departure, lime: Color("WidgetLime"))
    }
}

struct HomeDepartureRow: View {
    let entry: NextDeparturesEntry
    let departure: WidgetDepartureItem

    var body: some View {
        WidgetFlightyDepartureRow(entry: entry, departure: departure, lime: Color("WidgetLime"))
    }
}

struct NextDeparturesLockScreenView: View {
    let entry: NextDeparturesEntry

    private var lime: Color { Color("WidgetLime") }

    var body: some View {
        Group {
            if entry.snapshot.lockState == .premiumRequired {
                LockScreenPremiumLockedView()
            } else if let departure = entry.snapshot.departures.first {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Text(entry.snapshot.selection.fromStation.stopCode.uppercased())
                            .fontWeight(.bold)
                        Image(systemName: "tram.fill")
                            .font(.system(size: 9, weight: .bold))
                        Text(entry.snapshot.selection.toStation.stopCode.uppercased())
                            .fontWeight(.bold)
                        Spacer(minLength: 0)
                        Text(departure.departDate.formattedTransitTime(using: entry.timeFormat))
                            .fontWeight(.black)
                            .foregroundStyle(lime)
                    }
                    .font(.system(size: 13, design: .rounded))

                    HStack(spacing: 6) {
                        Text(lockScreenStatusText(for: departure))
                            .font(.system(size: 11, weight: .semibold))
                        if let badgeText = departure.badgeText {
                            Text("· \(badgeText)")
                                .font(.system(size: 11, weight: .bold))
                        }
                    }
                    .foregroundStyle(.secondary)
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
                        Text("Your first month of full access is included with the app.")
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
                        Text("Your first month of full access is included with the app.")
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
                colors: [Color.black, Color("TransitGreen")],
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

@available(iOS 18.0, *)
struct CommuteControlWidget: ControlWidget {
    static let kind = "com.harryuxd.gotransittracker.CommuteControl"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: LaunchCommuteControlIntent()) {
                Label("Commute", systemImage: "tram.fill")
            }
        }
        .displayName("Check Commute")
        .description("Quickly open the app to your commute departures.")
    }
}

@available(iOS 18.0, *)
struct LaunchCommuteControlIntent: AppIntent {
    static var title: LocalizedStringResource = "Open Commute"
    static var description = IntentDescription("Opens the app to your commute departures.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        return .result()
    }
}

@available(iOS 18.0, *)
struct AskGOControlWidget: ControlWidget {
    static let kind = "com.harryuxd.gotransittracker.AskGOControl"

    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: Self.kind) {
            ControlWidgetButton(action: LaunchAskGOControlIntent()) {
                Label("Ask GO", systemImage: "bubble.left.and.text.bubble.right.fill")
            }
        }
        .displayName("Ask GO")
        .description("Quickly open Ask GO in the app.")
    }
}

@available(iOS 18.0, *)
struct LaunchAskGOControlIntent: AppIntent {
    static var title: LocalizedStringResource = "Ask GO"
    static var description = IntentDescription("Opens Ask GO in the app.")
    static var openAppWhenRun: Bool = true

    @MainActor
    func perform() async throws -> some IntentResult {
        NotificationCenter.default.post(name: Notification.Name("goassistant.openAsk"), object: nil)
        return .result()
    }
}

@main
struct GoTransitTrackerWidgetsBundle: WidgetBundle {
    var body: some Widget {
        NextDeparturesWidget()
        NextDeparturesLockScreenWidget()
        TripReminderLiveActivityWidget()
        if #available(iOS 18.0, *) {
            CommuteControlWidget()
            AskGOControlWidget()
        }
    }
}
