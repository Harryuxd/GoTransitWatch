import WidgetKit
import SwiftUI
import AppIntents
import OSLog

private let widgetLogger = Logger(subsystem: "com.harryuxd.gotransittracker.GoTransitTrackerWidgets", category: "Timeline")

private enum WidgetStationPicker {
    static func sortedStations(excludingStopCode excluded: String?) -> [GOStation] {
        let sorted = StationCatalog.shared.stations.sorted {
            $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
        }
        guard let excluded, !excluded.isEmpty else { return sorted }
        return sorted.filter { $0.stopCode != excluded }
    }

    static func entities(for identifiers: [String], excludingStopCode excluded: String?) -> [StationEntity] {
        identifiers.compactMap { identifier in
            guard identifier != excluded else { return nil }
            return GOStation.station(forStopCode: identifier).map(StationEntity.init(station:))
        }
    }

    static func entities(matching string: String, excludingStopCode excluded: String?) -> [StationEntity] {
        let query = string.trimmingCharacters(in: .whitespacesAndNewlines)
        let pool = sortedStations(excludingStopCode: excluded)
        guard !query.isEmpty else { return pool.map(StationEntity.init(station:)) }
        return pool
            .filter {
                $0.displayName.localizedCaseInsensitiveContains(query) ||
                $0.stopCode.localizedCaseInsensitiveContains(query)
            }
            .map(StationEntity.init(station:))
    }
}

struct StationEntityQuery: EntityStringQuery {
    func entities(for identifiers: [String]) async throws -> [StationEntity] {
        WidgetStationPicker.entities(for: identifiers, excludingStopCode: nil)
    }

    func entities(matching string: String) async throws -> [StationEntity] {
        WidgetStationPicker.entities(matching: string, excludingStopCode: nil)
    }

    func suggestedEntities() async throws -> [StationEntity] {
        WidgetStationPicker.sortedStations(excludingStopCode: nil).map(StationEntity.init(station:))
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

    @Parameter(title: "From", query: StationEntityQuery())
    var fromStation: StationEntity?

    @Parameter(title: "To", query: DeparturesToStationEntityQuery())
    var toStation: StationEntity?

    init() {
        self.fromStation = nil
        self.toStation = nil
    }

    static var parameterSummary: some ParameterSummary {
        Summary("Show \(\.$fromStation) to \(\.$toStation)")
    }
}

/// “To” picker — excludes the selected From station (no Union → Union).
struct DeparturesToStationEntityQuery: EntityStringQuery {
    @IntentParameterDependency(\.$fromStation)
    private var configuration: IntentProjection<DeparturesWidgetIntent>?

    private var excludedFromStopCode: String? {
        configuration?.fromStation.stopCode
    }

    func entities(for identifiers: [String]) async throws -> [StationEntity] {
        WidgetStationPicker.entities(for: identifiers, excludingStopCode: excludedFromStopCode)
    }

    func entities(matching string: String) async throws -> [StationEntity] {
        WidgetStationPicker.entities(matching: string, excludingStopCode: excludedFromStopCode)
    }

    func suggestedEntities() async throws -> [StationEntity] {
        WidgetStationPicker
            .sortedStations(excludingStopCode: excludedFromStopCode)
            .map(StationEntity.init(station:))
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
            ? WidgetRouteSelection.alternateDestination(for: fromStation, defaults: SharedDefaults.userDefaults())
            : defaultSelection.toStation
        let toStation = configuration.toStation?.station ?? fallbackTo

        return WidgetRouteSelection.resolved(
            from: fromStation,
            to: toStation,
            serviceScope: scope
        )
    }
}

struct NextDeparturesHomeWidgetView: View {
    let entry: NextDeparturesEntry

    var body: some View {
        Group {
            if entry.snapshot.lockState == .premiumRequired {
                WidgetBoardPremiumLockedView()
            } else {
                WidgetRouteBoard(
                    selection: entry.snapshot.selection,
                    departures: entry.snapshot.departures,
                    timeFormat: entry.timeFormat,
                    updated: entry.snapshot.lastUpdated
                )
            }
        }
        .widgetURL(SharedDefaults.widgetRouteURL(
            from: entry.snapshot.selection.fromStation.stopCode,
            to: entry.snapshot.selection.toStation.stopCode
        ))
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
                    HStack(spacing: 5) {
                        Text(entry.snapshot.selection.fromStation.stopCode.uppercased())
                        Image(systemName: "arrow.right")
                            .font(.system(size: 9, weight: .bold))
                        Text(entry.snapshot.selection.toStation.stopCode.uppercased())
                    }
                    .font(.system(size: 13, weight: .semibold, design: .rounded))

                    HStack(spacing: 6) {
                        Text(lockScreenStatusText(for: departure))
                            .font(.system(size: 11, weight: .semibold))
                        if let badgeText = departure.badgeText {
                            Text("· \(badgeText)")
                                .font(.system(size: 11, weight: .medium))
                        }
                    }
                    .foregroundStyle(.secondary)

                    HStack(spacing: 4) {
                        Image(systemName: "clock")
                            .font(.system(size: 11, weight: .semibold))
                        Text(departure.departDate.formattedTransitTime(using: entry.timeFormat))
                            .font(WidgetShellTheme.departureTimeFont(size: 13))
                            .monospacedDigit()
                    }
                    .foregroundStyle(WidgetShellTheme.accent)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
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

struct LockScreenPremiumLockedView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("GO transit watch Pro")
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
        .configurationDisplayName("Routes")
        .description("Next departure times for your corridor with platform and status. Requires Pro.")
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
        .description("Requires GO transit watch Pro to show a live departure on your Lock Screen.")
        .supportedFamilies([.accessoryRectangular])
        .contentMarginsDisabled()
    }
}

// MARK: - My Trips widget

/// Editable widget "type" the user picks in the widget's Edit screen.
enum WidgetContentType: String, AppEnum {
    case savedTrains
    case route

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Content"
    static var caseDisplayRepresentations: [WidgetContentType: DisplayRepresentation] = [
        .savedTrains: "My saved trips",
        .route: "A route",
    ]
}

struct MyTrainsConfigIntent: WidgetConfigurationIntent {
    static var title: LocalizedStringResource = "Trains"
    static var description = IntentDescription("Show your saved trips, or the next departures for a route.")

    @Parameter(title: "Show", default: .savedTrains)
    var contentType: WidgetContentType

    @Parameter(title: "From", query: StationEntityQuery())
    var fromStation: StationEntity?

    @Parameter(title: "To", query: MyTrainsToStationEntityQuery())
    var toStation: StationEntity?

    init() {
        self.contentType = .savedTrains
        self.fromStation = nil
        self.toStation = nil
    }

    static var parameterSummary: some ParameterSummary {
        When(\.$contentType, .equalTo, WidgetContentType.route) {
            Summary("Show \(\.$contentType) from \(\.$fromStation) to \(\.$toStation)")
        } otherwise: {
            Summary("Show \(\.$contentType)")
        }
    }
}

struct MyTrainsToStationEntityQuery: EntityStringQuery {
    @IntentParameterDependency(\.$fromStation)
    private var configuration: IntentProjection<MyTrainsConfigIntent>?

    private var excludedFromStopCode: String? {
        configuration?.fromStation.stopCode
    }

    func entities(for identifiers: [String]) async throws -> [StationEntity] {
        WidgetStationPicker.entities(for: identifiers, excludingStopCode: excludedFromStopCode)
    }

    func entities(matching string: String) async throws -> [StationEntity] {
        WidgetStationPicker.entities(matching: string, excludingStopCode: excludedFromStopCode)
    }

    func suggestedEntities() async throws -> [StationEntity] {
        WidgetStationPicker
            .sortedStations(excludingStopCode: excludedFromStopCode)
            .map(StationEntity.init(station:))
    }
}

struct MyTrainsEntry: TimelineEntry {
    let date: Date
    let contentType: WidgetContentType
    let trains: [TripReminderPayload]
    /// Populated only in `.route` mode.
    let routeSnapshot: WidgetRouteSnapshot?
    let timeFormat: AppSettings.TimeFormat
    let lockState: WidgetLockState?
    /// `.savedTrains` mode with nothing saved → show the plan-a-trip CTA.
    let showEmptyCTA: Bool
}

struct MyTrainsProvider: AppIntentTimelineProvider {
    typealias Entry = MyTrainsEntry
    typealias Intent = MyTrainsConfigIntent

    func placeholder(in context: Context) -> MyTrainsEntry {
        MyTrainsEntry(
            date: Date(),
            contentType: .savedTrains,
            trains: [],
            routeSnapshot: nil,
            timeFormat: .twelveHour,
            lockState: nil,
            showEmptyCTA: true
        )
    }

    func snapshot(for configuration: MyTrainsConfigIntent, in context: Context) async -> MyTrainsEntry {
        await makeEntry(configuration)
    }

    func timeline(for configuration: MyTrainsConfigIntent, in context: Context) async -> Timeline<MyTrainsEntry> {
        let entry = await makeEntry(configuration)
        let now = Date()
        let nextDeparture = entry.trains.first?.departureDate
            ?? entry.routeSnapshot?.departures.first?.departDate
        let nextRefresh: Date = {
            guard let nextDeparture else { return now.addingTimeInterval(20 * 60) }
            return nextDeparture.timeIntervalSince(now) <= 10 * 60
                ? now.addingTimeInterval(5 * 60)
                : now.addingTimeInterval(15 * 60)
        }()
        return Timeline(entries: [entry], policy: .after(nextRefresh))
    }

    private func makeEntry(_ configuration: MyTrainsConfigIntent) async -> MyTrainsEntry {
        let loader = GOTransitWidgetDataLoader()
        let timeFormat = loader.timeFormat()

        guard SharedDefaults.widgetEntitlementSnapshot().hasAccess(to: .widgets) else {
            return MyTrainsEntry(date: Date(), contentType: configuration.contentType, trains: [], routeSnapshot: nil, timeFormat: timeFormat, lockState: .premiumRequired, showEmptyCTA: false)
        }

        if configuration.contentType == .route {
            let selection = routeSelection(configuration: configuration, loader: loader)
            let snapshot = await loader.loadSnapshot(selection: selection)
            return MyTrainsEntry(date: Date(), contentType: .route, trains: [], routeSnapshot: snapshot, timeFormat: timeFormat, lockState: nil, showEmptyCTA: false)
        }

        let trains = SharedDefaults.savedTrainsForWidget()
        return MyTrainsEntry(
            date: Date(),
            contentType: .savedTrains,
            trains: trains,
            routeSnapshot: nil,
            timeFormat: timeFormat,
            lockState: nil,
            showEmptyCTA: trains.isEmpty
        )
    }

    private func routeSelection(configuration: MyTrainsConfigIntent, loader: GOTransitWidgetDataLoader) -> WidgetRouteSelection {
        let defaultSelection = loader.defaultSelection()
        let from = configuration.fromStation?.station ?? defaultSelection.fromStation
        let fallbackTo = defaultSelection.toStation.stopCode == from.stopCode
            ? WidgetRouteSelection.alternateDestination(for: from, defaults: SharedDefaults.userDefaults())
            : defaultSelection.toStation
        let to = configuration.toStation?.station ?? fallbackTo
        return WidgetRouteSelection.resolved(from: from, to: to, serviceScope: .trainsOnly)
    }
}

struct MyTrainsWidgetView: View {
    let entry: MyTrainsEntry

    var body: some View {
        Group {
            if entry.lockState == .premiumRequired {
                WidgetBoardPremiumLockedView()
            } else if entry.contentType == .route {
                NextDeparturesHomeWidgetView(
                    entry: NextDeparturesEntry(
                        date: entry.date,
                        snapshot: entry.routeSnapshot ?? GOTransitWidgetDataLoader().placeholderSnapshot(),
                        timeFormat: entry.timeFormat
                    )
                )
            } else if entry.showEmptyCTA {
                WidgetMyTrainsBoard(trains: [], timeFormat: entry.timeFormat, updated: entry.date)
                    .widgetURL(planTripURL)
            } else {
                WidgetMyTrainsBoard(
                    trains: entry.trains,
                    timeFormat: entry.timeFormat,
                    updated: entry.date
                )
                .widgetURL(myTrainsURL(for: entry.trains.first))
            }
        }
    }

    private var planTripURL: URL? {
        let selection = GOTransitWidgetDataLoader().defaultSelection()
        return SharedDefaults.widgetRouteURL(from: selection.fromStation.stopCode, to: selection.toStation.stopCode)
    }

    private func myTrainsURL(for train: TripReminderPayload?) -> URL? {
        guard let train else { return planTripURL }
        return SharedDefaults.tripDetailURL(
            from: train.fromCode,
            to: train.toCode,
            tripNumber: train.tripNumber,
            departDate: train.departureDate,
            arrivalDate: train.arrivalDate,
            lineCode: train.lineCode,
            lineName: train.lineName,
            platformText: train.platformText
        )
    }
}

struct MyTrainsWidget: Widget {
    let kind = "MyTrainsWidget"

    var body: some WidgetConfiguration {
        AppIntentConfiguration(kind: kind, intent: MyTrainsConfigIntent.self, provider: MyTrainsProvider()) { entry in
            MyTrainsWidgetView(entry: entry)
        }
        .configurationDisplayName("My Trips")
        .description("Your saved trips or a route, with simple times, platform, and status. Requires Pro.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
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
        // Controls run in the widget-extension process, so a NotificationCenter post
        // never reaches the app. Stash a deep link the app drains when it activates.
        let defaults = SharedDefaults.userDefaults()
        let from = defaults.string(forKey: SharedDefaults.widgetInitialFromStopCodeKey)
            ?? defaults.string(forKey: "settings.lastFromStopCode")
        let to = defaults.string(forKey: SharedDefaults.widgetInitialToStopCodeKey)
            ?? defaults.string(forKey: "settings.lastToStopCode")
        if let from, let to, let url = SharedDefaults.widgetRouteURL(from: from, to: to) {
            SharedDefaults.setPendingControlDeepLink(url)
        }
        return .result()
    }
}

@main
struct GoTransitTrackerWidgetsBundle: WidgetBundle {
    var body: some Widget {
        NextDeparturesWidget()
        MyTrainsWidget()
        NextDeparturesLockScreenWidget()
        TripReminderLiveActivityWidget()
        if #available(iOS 18.0, *) {
            CommuteControlWidget()
        }
    }
}
