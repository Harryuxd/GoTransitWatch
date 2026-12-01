//
//  ShellAddRouteFlow.swift
//  Go Transit-Tracker
//
//  "Add Route" flow hosted in the rightmost Search tab. The rider
//  enters a bus/line number first (like entering an airline), which reveals the
//  route's stops for From then To as chained token fields. Three find modes:
//    • By route/line number  → route → (direction) → boarding stop → get-off stop
//    • By stops (From → To)  → corridor picker
//    • By stop               → single stop → reachable destination
//  Finishing lands on the Routes board (corridor + service mode) where trips can
//  be added to My Trips.
//
//  App-only (bus route/stop search never touches the train-only widget target).
//

import PostHog
import SwiftUI
import Combine

/// Wraps chips onto new rows. Keeps every serving route visible at busy terminals
/// and lays out onboarding station search results.
struct WrappingChipLayout: Layout {
    private let spacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width: proposal.width ?? .infinity, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let positions = arrange(width: bounds.width, subviews: subviews).positions
        for (index, view) in subviews.enumerated() {
            view.place(at: CGPoint(x: bounds.minX + positions[index].x, y: bounds.minY + positions[index].y),
                       anchor: .topLeading, proposal: ProposedViewSize(view.sizeThatFits(.unspecified)))
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> (size: CGSize, positions: [CGPoint]) {
        var positions: [CGPoint] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var usedWidth: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            positions.append(CGPoint(x: x, y: y))
            usedWidth = max(usedWidth, x + size.width)
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return (CGSize(width: usedWidth, height: y + rowHeight), positions)
    }
}

// MARK: - Model

/// Builds the Search tab's models at launch idle so the first tap adopts
/// ready objects instead of constructing them (and their saved state) on the tap.
@MainActor
enum ShellAddRouteFlowPrewarm {
    private static var model: ShellAddRouteModel?
    private static var routeViewModel: GoViewModel?

    static func makeRouteViewModel() -> GoViewModel {
        GoViewModel(persistsRouteSelection: false, showsUpcomingDepartures: true, offersNextServiceDay: true)
    }

    static func prewarm() {
        if model == nil { model = ShellAddRouteModel() }
        if routeViewModel == nil { routeViewModel = makeRouteViewModel() }
    }

    static func takeModel() -> ShellAddRouteModel {
        defer { model = nil }
        return model ?? ShellAddRouteModel()
    }

    static func takeRouteViewModel() -> GoViewModel {
        defer { routeViewModel = nil }
        return routeViewModel ?? makeRouteViewModel()
    }
}

@MainActor
final class ShellAddRouteModel: ObservableObject {

    enum Step: Equatable {
        case entry              // unified search + MORE modes
        case routeSearch        // route/line number only
        case routeDirection     // pick a bus direction (>1 variant)
        case routeBoarding      // pick boarding stop along the route
        case routeDestination   // pick get-off stop (downstream)
        case corridorFrom       // by stops: pick From
        case corridorTo         // by stops: pick To
        case stopPick           // by stop: pick a stop
        case stopDestination    // by stop: pick a reachable destination
        case result
        case place              // GO stops closest to a place
    }

    struct ResultContext: Equatable {
        let fromCode: String
        let fromName: String
        let toCode: String
        let toName: String
        let mode: RouteServiceMode
        let routeLabel: String?
    }

    @Published var step: Step = .entry

    // Unified / route search
    @Published var query = ""
    @Published var routeResults: [ShellRouteEntry] = []
    @Published var stopResults: [GOStopEntry] = []
    @Published private(set) var servingRoutesByStop: [String: [String]] = [:]
    @Published var isCatalogLoading = false

    // Route path
    @Published private(set) var selectedRoute: ShellRouteEntry?
    @Published private(set) var selectedDirection: ShellRouteDirection?
    @Published private(set) var routeStops: [RouteStop] = []
    @Published var isLoadingStops = false
    @Published var stopsError = false
    @Published private(set) var boardingStop: RouteStop?
    @Published var routeStopQuery = ""

    // Corridor path
    @Published private(set) var corridorFrom: GOStation?
    /// Stop codes directly reachable from `corridorFrom` (same source the "by
    /// stop" path already trusts for its destination list) — gates which
    /// suggestions appear for To so riders can't pick a stop with no real
    /// connection (e.g. Brampton → Milton, different lines with no interchange
    /// in that direction). `nil` means not loaded yet (don't filter); an empty
    /// set means the lookup genuinely found nothing reachable today.
    @Published private(set) var corridorReachableCodes: Set<String>?
    @Published private(set) var isLoadingCorridorReachability = false

    // Single-stop path
    @Published private(set) var pickedStop: GOStation?
    @Published private(set) var destinations: [StopDestinationLine] = []
    @Published var isLoadingDestinations = false
    @Published var destinationsError = false

    // Corridor / stop inline search
    @Published var innerStopQuery = ""
    @Published var innerStopResults: [GOStopEntry] = []

    /// All / Buses / Trains network scope for the whole Find Route flow. "All"
    /// searches stops and routes on both networks; train + bus itineraries need
    /// the RAPTOR planner (the OpenData Journey API can't plan them). Defaults to All.
    @Published var serviceMode: RouteServiceMode = .both

    @Published private(set) var isEditingFrom = false
    @Published private(set) var result: ResultContext?
    /// Shown as an editable chip once From + To are committed.
    @Published var selectedDate = Date()
    /// New Search design: depart or arrive time. `selectedDate` follows its day.
    @Published private(set) var tripTime = SearchTripTime.now

    func setTripTime(_ time: SearchTripTime) {
        tripTime = time
        let day = time.serviceDay(now: Date())
        if !Calendar.current.isDate(day, inSameDayAs: selectedDate) { selectedDate = day }
    }

    // Places
    /// Set when an endpoint came from a place or the rider's location, not a stop they chose.
    @Published private(set) var fromEndpoint: SearchPlaceEndpoint?
    @Published private(set) var toEndpoint: SearchPlaceEndpoint?
    /// To was chosen before From.
    @Published private(set) var pendingTo: GOStation?
    @Published private(set) var shownPlace: SearchPlace?
    @Published private(set) var placeStops: [PlaceStop] = []
    @Published private(set) var isLoadingPlaceStops = false
    /// Waiting for a first location fix to fill From.
    @Published var wantsCurrentLocation = false
    private var placeRequest = UUID()

    /// Two fields (From and To) are on screen.
    var isPlanningDirections: Bool {
        guard selectedRoute == nil, pickedStop == nil else { return false }
        return step == .corridorFrom || step == .corridorTo || step == .result
    }

    var fromTitle: String? { fromEndpoint?.place.name ?? corridorFrom?.displayName ?? boardingStop?.name ?? pickedStop?.displayName }
    var fromIsCurrentLocation: Bool { fromEndpoint?.place.name == String(localized: "Current location") }
    var toIsCurrentLocation: Bool { toEndpoint?.place.name == String(localized: "Current location") }
    var toTitle: String? { toEndpoint?.place.name ?? result?.toName ?? pendingTo?.displayName }

    func place(for entry: GOStopEntry) -> SearchPlace {
        let point = GOStopCoordinateDirectory.coordinate(forCode: entry.code)
        return SearchPlace(name: entry.name, address: entry.kind.label,
                           latitude: point?.latitude ?? 0, longitude: point?.longitude ?? 0, stopCode: entry.code)
    }

    private func clearPlaces() {
        placeRequest = UUID()
        fromEndpoint = nil
        toEndpoint = nil
        isChoosingStops = false
        pendingTo = nil
        shownPlace = nil
        placeStops = []
        wantsCurrentLocation = false
    }

    /// The GO stop for a place: itself if it is one, otherwise the closest.
    private func stop(for place: SearchPlace, excluding code: String?) async -> (station: GOStation, endpoint: SearchPlaceEndpoint?)? {
        if let code = place.stopCode { return (resolveStation(forCode: code), nil) }
        let options = PlaceTripPlanner.candidates(from: await GOStopProximity.stops(near: place.location, limit: 120))
        guard let best = GOStopProximity.best(of: options, excluding: code) else { return nil }
        return (resolveStation(best.entry), SearchPlaceEndpoint(place: place, stop: best, options: options))
    }

    /// Finding the best stops; results wait for it.
    @Published private(set) var isChoosingStops = false

    /// Swaps the closest stops for the ones that make the best trip.
    func improveStops() async {
        guard let current = result, selectedRoute == nil, fromEndpoint != nil || toEndpoint != nil else { return }
        let from = fromEndpoint, to = toEndpoint
        func candidates(_ endpoint: SearchPlaceEndpoint?, _ code: String) -> [PlaceTripPlanner.Candidate] {
            guard let endpoint else { return [.init(code: code, access: nil)] }
            let stops = endpoint.isManual ? [endpoint.stop] : endpoint.options
            return stops.map { .init(code: resolveStation($0.entry).stopCode, access: PlaceAccess(distance: $0.distance)) }
        }
        let origins = candidates(from, current.fromCode), targets = candidates(to, current.toCode)
        guard origins.count > 1 || targets.count > 1 else { return }
        let request = UUID()
        placeRequest = request
        isChoosingStops = true
        let plan = await PlaceTripPlanner.best(from: origins, to: targets, time: tripTime)
        guard placeRequest == request else { return }
        isChoosingStops = false
        guard let plan, result == current else { return }
        let pair = plan.pair
        // The search for this pair shows these trips first instead of planning again.
        PlannedTripSeeds.store(plan)
        func moved(_ endpoint: SearchPlaceEndpoint?, _ code: String) -> SearchPlaceEndpoint? {
            guard let endpoint, let stop = endpoint.options.first(where: { resolveStation($0.entry).stopCode == code }) else { return endpoint }
            return SearchPlaceEndpoint(place: endpoint.place, stop: stop, options: endpoint.options, isManual: endpoint.isManual)
        }
        fromEndpoint = moved(from, pair.from)
        toEndpoint = moved(to, pair.to)
        applyEndpoints()
    }

    /// Other stops for one end, judged with the other end as it is.
    func rankedStops(isFrom: Bool) async -> [PlaceTripPlanner.Ranked] {
        guard let current = result, let endpoint = isFrom ? fromEndpoint : toEndpoint else { return [] }
        let far = isFrom ? toEndpoint : fromEndpoint
        let other = PlaceTripPlanner.Candidate(code: isFrom ? current.toCode : current.fromCode, access: far?.access)
        return await PlaceTripPlanner.ranked(options: endpoint.options.map { ($0, resolveStation($0.entry).stopCode) },
                                             other: other, isFrom: isFrom, time: tripTime)
    }

    /// The rider picked another stop for this end.
    func useStop(_ stop: PlaceStop, isFrom: Bool) {
        ShellHaptics.selection()
        guard let endpoint = isFrom ? fromEndpoint : toEndpoint else { return }
        let changed = SearchPlaceEndpoint(place: endpoint.place, stop: stop, options: endpoint.options, isManual: true)
        if isFrom { fromEndpoint = changed } else { toEndpoint = changed }
        applyEndpoints()
    }

    func setAccessMinutes(_ minutes: Int, isFrom: Bool) {
        if isFrom { fromEndpoint?.access.minutes = minutes } else { toEndpoint?.access.minutes = minutes }
    }

    private func applyEndpoints() {
        guard let current = result else { return }
        let from = fromEndpoint.map { resolveStation($0.stop.entry) }
        let to = toEndpoint.map { resolveStation($0.stop.entry) }
        let fromCode = from?.stopCode ?? current.fromCode, toCode = to?.stopCode ?? current.toCode
        guard fromCode != toCode, fromCode != current.fromCode || toCode != current.toCode else { return }
        if let from { corridorFrom = from }
        result = ResultContext(fromCode: fromCode, fromName: from?.displayName ?? current.fromName,
                               toCode: toCode, toName: to?.displayName ?? current.toName,
                               mode: current.mode, routeLabel: current.routeLabel)
    }

    /// Plans to a place. `current` is where the rider is, when known.
    func directions(to place: SearchPlace, from current: SearchPlace?) async {
        beginCorridor()
        await choose(place, isFrom: false)
        if let current { await choose(current, isFrom: true) }
    }

    /// Fills one end with a place, committing once both are known.
    func choose(_ place: SearchPlace, isFrom: Bool) async {
        let request = UUID()
        placeRequest = request
        let other = isFrom ? (result?.toCode ?? pendingTo?.stopCode) : corridorFrom?.stopCode
        guard let found = await stop(for: place, excluding: other), placeRequest == request else { return }
        guard found.station.stopCode != other else { return }
        if isFrom {
            wantsCurrentLocation = false
            fromEndpoint = found.endpoint
            selectCorridorFrom(found.station, keepsEndpoint: true)
        } else {
            toEndpoint = found.endpoint
            if corridorFrom == nil {
                pendingTo = found.station
                withAnimation(Self.chainAnimation) { step = .corridorFrom }
                innerStopQuery = ""
            } else {
                selectCorridorTo(found.station, keepsEndpoint: true)
            }
        }
        if step == .result { await improveStops() }
    }

    func show(_ place: SearchPlace) async {
        let request = UUID()
        placeRequest = request
        shownPlace = place
        placeStops = []
        isLoadingPlaceStops = true
        withAnimation(Self.chainAnimation) { step = .place }
        let stops = await GOStopProximity.stops(near: place.location, mode: serviceMode)
        guard placeRequest == request else { return }
        placeStops = stops
        isLoadingPlaceStops = false
    }

    func commitRoute(
        fromCode: String,
        fromName: String,
        toCode: String,
        toName: String,
        mode: RouteServiceMode,
        routeLabel: String?
    ) {
        isEditingFrom = false
        result = ResultContext(
            fromCode: fromCode,
            fromName: fromName,
            toCode: toCode,
            toName: toName,
            mode: mode,
            routeLabel: routeLabel
        )
        withAnimation(Self.chainAnimation) {
            step = .result
        }

        let record = ShellRecentSearch(
            fromCode: fromCode,
            fromName: fromName,
            toCode: toCode,
            toName: toName,
            routeCode: selectedRoute?.code,
            routeName: selectedRoute?.name,
            routeKind: selectedRoute?.kind.rawValue,
            directionCode: selectedDirection?.direction,
            directionName: selectedDirection?.directionName,
            modeRaw: mode.rawValue,
            routeLabel: routeLabel,
            timestamp: Date()
        )
        Task { @MainActor in
            AppSettings.shared.recordShellRecentSearch(record)
            AppStoreReviewPromptCoordinator.shared.registerSearchCompleted()
        }
    }

    /// Shared spring used whenever a field commits into a chip and the next
    /// field slides in beside it — keeps every step transition consistent.
    static let chainAnimation: Animation = .spring(response: 0.38, dampingFraction: 0.82)

    private let catalog = ShellRouteCatalog.shared
    private let stopCatalog = GOStopSearchCatalog.shared
    private var loadedServingRoutes = Set<String>()
    private var loadingServingRoutes = Set<String>()

    func servingRouteCodes(for entry: GOStopEntry) -> [String] {
        if let routes = servingRoutesByStop[entry.code] { return routes }
        guard entry.kind.isRail else { return [] }
        return GOStation.station(forStopCode: entry.code)?.lines.map { GOLine.normalizedCode($0) } ?? []
    }

    /// Enrich visible suggestions without delaying the stop search itself.
    func loadServingRoutes(for entry: GOStopEntry, service: GOTransitService? = nil) async {
        let service = service ?? GOTransitService.shared
        guard !loadedServingRoutes.contains(entry.code), loadingServingRoutes.insert(entry.code).inserted else { return }
        defer { loadingServingRoutes.remove(entry.code) }
        let railCodes = servingRouteCodes(for: entry)
        guard entry.kind.servesBus else {
            servingRoutesByStop[entry.code] = railCodes
            loadedServingRoutes.insert(entry.code)
            return
        }
        // Combined hubs also have a separate bus boarding location.
        let stopCode = entry.kind.isRail ? BusConnectionPlanner.busEndpoint(for: entry.code) : entry.code
        guard let response = try? await service.getStopDestinations(stopCode: stopCode, from: "0000", to: "2359"),
              !Task.isCancelled else { return }
        let confirmedCodes = response.destinationLines.map { GOLine.normalizedCode($0.lineCode) }
            .filter { code in entry.kind.isRail || code.first?.isNumber == true }
        servingRoutesByStop[entry.code] = Set(railCodes + confirmedCodes).sorted { lhs, rhs in
            let lhsRail = GOLine.find(code: lhs) != nil || lhs == UPExpressBrand.routeID
            let rhsRail = GOLine.find(code: rhs) != nil || rhs == UPExpressBrand.routeID
            if lhsRail != rhsRail { return lhsRail }
            return lhs.localizedStandardCompare(rhs) == .orderedAscending
        }
        loadedServingRoutes.insert(entry.code)
    }

    // MARK: Lifecycle

    func prepare() async {
        if catalog.isEmpty { isCatalogLoading = true }
        async let routes: Void = catalog.refreshIfNeeded()
        async let stops: Void = stopCatalog.refreshIfNeeded()
        _ = await (routes, stops)
        isCatalogLoading = false
        recomputeSearch(query)
    }

    func reset() {
        clearPlaces()
        isEditingFrom = false
        step = .entry
        query = ""
        routeResults = []
        stopResults = []
        selectedRoute = nil
        selectedDirection = nil
        routeStops = []
        stopsError = false
        boardingStop = nil
        routeStopQuery = ""
        corridorFrom = nil
        corridorReachableCodes = nil
        pickedStop = nil
        destinations = []
        destinationsError = false
        innerStopQuery = ""
        innerStopResults = []
        result = nil
        serviceMode = .both
        selectedDate = Date()
        tripTime = .now
        recomputeSearch("")
    }

    // MARK: Unified search (entry + routeSearch)

    func recomputeSearch(_ text: String) {
        let routesOnly = step == .routeSearch
        let mode = serviceMode
        Task.detached(priority: .userInitiated) { [catalog, stopCatalog] in
            let routes = catalog.search(query: text, limit: 25)
                .filter { Self.routeMatches($0, mode: mode) }
            let stops = routesOnly
                ? []
                : stopCatalog.search(query: text, mode: mode, limit: 25)
            await MainActor.run {
                self.routeResults = routes
                self.stopResults = stops
            }
        }
    }

    /// Whether a route/line belongs to the active network scope.
    nonisolated static func routeMatches(_ route: ShellRouteEntry, mode: RouteServiceMode) -> Bool {
        switch mode {
        case .trains: return route.kind == .train
        case .buses:  return route.kind == .bus
        case .both:   return true
        }
    }

    /// Results keep their committed corridor when changing the service mode.
    /// During stop picking, changing networks still clears incompatible selections.
    func setServiceMode(_ mode: RouteServiceMode) {
        guard serviceMode != mode else { return }
        ShellHaptics.selection()
        if step == .result, result != nil {
            withAnimation(Self.chainAnimation) { serviceMode = mode }
            return
        }
        withAnimation(Self.chainAnimation) {
            isEditingFrom = false
            result = nil
            clearPlaces()
            serviceMode = mode
            selectedRoute = nil
            selectedDirection = nil
            boardingStop = nil
            routeStops = []
            corridorFrom = nil
            corridorReachableCodes = nil
            pickedStop = nil
            destinations = []
            if step != .entry && step != .routeSearch { step = .entry }
        }
        recomputeSearch(query)
        recomputeInnerStops(innerStopQuery)
    }

    /// Inspect every vehicle: the first vehicle alone cannot identify a mixed trip.
    static func tripMatches(_ trip: GoViewModel.GoTrip, mode: RouteServiceMode) -> Bool {
        let modes = trip.journeyLegs?.map(\.mode) ?? []
        let servedModes = modes.isEmpty ? [trip.mode] : modes
        switch mode {
        case .both: return true
        case .trains: return servedModes.allSatisfy { $0 == .train }
        case .buses: return servedModes.allSatisfy { $0 == .bus }
        }
    }

    /// Direct only hides itineraries with a change. RAPTOR's first round always yields
    /// the direct options and its Pareto filter only drops trips with more transfers,
    /// so hiding after the search never loses a direct trip.
    static func tripMatches(_ trip: GoViewModel.GoTrip, mode: RouteServiceMode, directOnly: Bool) -> Bool {
        tripMatches(trip, mode: mode) && (!directOnly || trip.transferCount == 0)
    }

    func filteredTrips(_ trips: [GoViewModel.GoTrip], directOnly: Bool = false) -> [GoViewModel.GoTrip] {
        trips.filter { Self.tripMatches($0, mode: serviceMode, directOnly: directOnly) }
    }

    // MARK: Route path

    /// "More" → find by route number. Clears any other path's leftover state so
    /// stale chips can't appear when the rider switches find modes.
    func beginRouteSearch() {
        ShellHaptics.selection()
        clearPlaces()
        withAnimation(Self.chainAnimation) {
            isEditingFrom = false
            result = nil
            corridorFrom = nil
            corridorReachableCodes = nil
            pickedStop = nil
            destinations = []
            step = .routeSearch
        }
        query = ""
        recomputeSearch("")
    }

    func selectRoute(_ route: ShellRouteEntry) {
        guard selectedRoute?.id != route.id || result == nil else { return }
        ShellHaptics.selection()
        clearPlaces()

        withAnimation(Self.chainAnimation) {
            isEditingFrom = false
            result = nil
            selectedRoute = route
            selectedDirection = nil
            boardingStop = nil
            routeStops = []
            stopsError = false
            routeStopQuery = ""
            corridorFrom = nil
            corridorReachableCodes = nil
            pickedStop = nil
            destinations = []
            step = .routeBoarding
        }

        if route.kind == .train {
            Task { await loadTrainStops(route) }
        } else {
            // Skip the direction step — load all stops across directions/variants
            Task { await loadAllBusStops(route) }
        }
    }

    func selectDirection(_ direction: ShellRouteDirection) {
        ShellHaptics.selection()
        selectedDirection = direction
        step = .routeBoarding
        Task { await loadBusStops(direction: direction) }
    }

    /// Tapping the committed "route" chip — back to the primary search field.
    func editRoute() {
        ShellHaptics.selection()
        withAnimation(Self.chainAnimation) {
            isEditingFrom = false
            result = nil
            selectedRoute = nil
            selectedDirection = nil
            routeStops = []
            boardingStop = nil
            step = .entry
        }
        query = ""
        recomputeSearch("")
    }

    /// Tapping the committed "direction" chip.
    func editDirection() {
        ShellHaptics.selection()
        withAnimation(Self.chainAnimation) {
            boardingStop = nil
            routeStops = []
            step = .routeDirection
        }
    }

    /// Tapping the committed "from" chip (boarding stop / corridor from / single stop).
    func editFrom() {
        ShellHaptics.selection()
        withAnimation(Self.chainAnimation) {
            isEditingFrom = result != nil
            if let route = selectedRoute {
                step = .routeBoarding
                if routeStops.isEmpty {
                    Task {
                        if route.kind == .train {
                            await loadTrainStops(route)
                        } else if let dir = selectedDirection {
                            await loadBusStops(direction: dir)
                        } else {
                            await loadAllBusStops(route)
                        }
                    }
                }
            } else if pickedStop != nil {
                step = .stopPick
            } else {
                step = .corridorFrom
            }
            routeStopQuery = ""
            innerStopQuery = ""
        }
        recomputeInnerStops("")
    }

    /// Tapping the committed "to" chip once the route is fully resolved.
    func editTo() {
        ShellHaptics.selection()
        withAnimation(Self.chainAnimation) {
            isEditingFrom = false
            routeStopQuery = ""
            innerStopQuery = ""
            if let route = selectedRoute {
                step = .routeDestination
                if routeStops.isEmpty {
                    Task {
                        if route.kind == .train {
                            await loadTrainStops(route)
                        } else if let dir = selectedDirection {
                            await loadBusStops(direction: dir)
                        } else {
                            await loadAllBusStops(route)
                        }
                    }
                }
            } else if let stop = pickedStop {
                step = .stopDestination
                if destinations.isEmpty {
                    Task { await loadDestinations(for: stop) }
                }
            } else {
                step = .corridorTo
            }
        }
        recomputeInnerStops("")
    }

    private func loadTrainStops(_ route: ShellRouteEntry) async {
        isLoadingStops = true
        stopsError = false
        defer { isLoadingStops = false }
        do {
            routeStops = try await RouteStopsProvider.trainStops(lineCode: route.code)
        } catch {
            stopsError = true
        }
    }

    /// Loads all stops across all directions/variants for a bus route,
    /// skipping the direction picker step entirely.
    private func loadAllBusStops(_ route: ShellRouteEntry) async {
        isLoadingStops = true
        stopsError = false
        defer { isLoadingStops = false }
        do {
            routeStops = try await RouteStopsProvider.allBusStops(route: route)
        } catch {
            stopsError = true
        }
    }

    private func loadBusStops(direction: ShellRouteDirection) async {
        isLoadingStops = true
        stopsError = false
        defer { isLoadingStops = false }
        do {
            routeStops = try await RouteStopsProvider.busStops(
                lineCode: direction.lineCode,
                direction: direction.direction
            )
        } catch {
            stopsError = true
        }
    }

    func retryRouteStops() {
        guard let route = selectedRoute else { return }
        if route.kind == .train {
            Task { await loadTrainStops(route) }
        } else {
            Task { await loadAllBusStops(route) }
        }
    }

    var boardingCandidates: [RouteStop] {
        filterRouteStops(routeStops, query: routeStopQuery)
    }

    var destinationCandidates: [RouteStop] {
        guard let boardingStop else { return [] }
        let downstream = RouteStopsProvider.downstream(of: boardingStop.code, in: routeStops)
        return filterRouteStops(downstream, query: routeStopQuery)
    }

    private func filterRouteStops(_ stops: [RouteStop], query: String) -> [RouteStop] {
        let q = SearchText.normalized(query)
        guard !q.isEmpty else { return stops }
        return stops.filter { SearchText.normalized($0.name).contains(q) || $0.code.lowercased().contains(q) }
    }

    func selectBoarding(_ stop: RouteStop) {
        ShellHaptics.selection()
        boardingStop = stop
        routeStopQuery = ""
        if commitEditedFrom(code: stop.code, name: stop.name) { return }
        withAnimation(Self.chainAnimation) {
            step = .routeDestination
        }
    }

    func selectRouteDestination(_ stop: RouteStop) {
        guard let route = selectedRoute, let boardingStop else { return }
        ShellHaptics.selection()
        commitRoute(
            fromCode: boardingStop.code,
            fromName: boardingStop.name,
            toCode: stop.code,
            toName: stop.name,
            mode: route.kind == .train ? .trains : .buses,
            routeLabel: route.displayTitle
        )
    }

    /// An endpoint edit commits against the existing destination instead of restarting the chain.
    private func commitEditedFrom(code: String, name: String) -> Bool {
        guard isEditingFrom, let previous = result else { return false }
        commitRoute(fromCode: code, fromName: name, toCode: previous.toCode, toName: previous.toName,
                    mode: previous.mode, routeLabel: previous.routeLabel)
        return true
    }

    // MARK: Corridor path (From → To)

    /// "More" → find by stops, or tapping a stop suggestion on the entry screen.
    /// Clears any other path's leftover state so stale chips can't reappear.
    func beginCorridor(from station: GOStation? = nil) {
        ShellHaptics.selection()
        clearPlaces()
        withAnimation(Self.chainAnimation) {
            isEditingFrom = false
            result = nil
            selectedRoute = nil
            selectedDirection = nil
            routeStops = []
            boardingStop = nil
            pickedStop = nil
            destinations = []
            corridorFrom = station
            corridorReachableCodes = nil
            step = station == nil ? .corridorFrom : .corridorTo
        }
        innerStopQuery = ""
        innerStopResults = []
        recomputeInnerStops("")
        if let station { loadCorridorReachability(for: station) }
    }

    func selectCorridorFrom(_ station: GOStation, keepsEndpoint: Bool = false) {
        ShellHaptics.selection()
        if !keepsEndpoint { fromEndpoint = nil }
        wantsCurrentLocation = false
        corridorFrom = station
        corridorReachableCodes = nil
        innerStopQuery = ""
        if commitEditedFrom(code: station.stopCode, name: station.displayName) {
            loadCorridorReachability(for: station)
            return
        }
        if let to = pendingTo, to.stopCode != station.stopCode {
            loadCorridorReachability(for: station)
            selectCorridorTo(to, keepsEndpoint: true)
            return
        }
        withAnimation(Self.chainAnimation) {
            step = .corridorTo
        }
        recomputeInnerStops("")
        loadCorridorReachability(for: station)
    }

    func selectCorridorTo(_ station: GOStation, keepsEndpoint: Bool = false) {
        guard let corridorFrom else { return }
        ShellHaptics.selection()
        if !keepsEndpoint { toEndpoint = nil }
        pendingTo = nil
        commitRoute(
            fromCode: corridorFrom.stopCode,
            fromName: corridorFrom.displayName,
            toCode: station.stopCode,
            toName: station.displayName,
            // RAPTOR plans train + bus itineraries, so search both networks.
            mode: AppSettings.plansWithRaptor ? .both : serviceMode,
            routeLabel: nil
        )
    }

    /// Reverses a committed From/To corridor result — mirrors the swap arrow on
    /// the Routes tab's From/To row. Only meaningful for the stops-based
    /// corridor path (a route-number or single-stop result has no symmetric
    /// "To" to swap back into).
    func swapCorridorResult() {
        guard let result, selectedRoute == nil, pickedStop == nil else { return }
        ShellHaptics.swap()
        let newFrom = resolveStation(forCode: result.toCode)
        withAnimation(Self.chainAnimation) {
            corridorFrom = newFrom
            (fromEndpoint, toEndpoint) = (toEndpoint, fromEndpoint)
            self.result = ResultContext(
                fromCode: result.toCode,
                fromName: result.toName,
                toCode: result.fromCode,
                toName: result.fromName,
                mode: result.mode,
                routeLabel: result.routeLabel
            )
        }
        loadCorridorReachability(for: newFrom)
    }

    // MARK: Recents

    func startFromRecent(_ recent: ShellRecentSearch) {
        ShellHaptics.selection()
        clearPlaces()

        // 1. If it was a route-based search (bus or train):
        if let routeCode = recent.routeCode, !routeCode.isEmpty {
            let kind: ShellRouteEntry.Kind = (recent.routeKind == "bus") ? .bus : .train
            let foundRoute = catalog.entry(forCode: routeCode, kind: kind) ?? ShellRouteEntry(
                code: routeCode,
                name: recent.routeName ?? routeCode,
                kind: kind,
                directions: []
            )
            selectedRoute = foundRoute

            if let dirCode = recent.directionCode, !dirCode.isEmpty {
                selectedDirection = foundRoute.directions.first { $0.direction.caseInsensitiveCompare(dirCode) == .orderedSame }
                    ?? ShellRouteDirection(lineCode: routeCode, direction: dirCode, display: recent.directionName ?? "")
            } else {
                selectedDirection = nil
            }

            boardingStop = RouteStop(
                code: recent.fromCode,
                name: recent.fromName,
                order: 0,
                isMajor: false
            )
            corridorFrom = nil
            pickedStop = nil

            // Preload stops in background so editing From or To is instantaneous
            let dir = selectedDirection
            Task { [weak self, foundRoute, dir] in
                let stops: [RouteStop]
                if foundRoute.kind == .train {
                    stops = (try? await RouteStopsProvider.trainStops(lineCode: foundRoute.code)) ?? []
                } else if let dir {
                    stops = (try? await RouteStopsProvider.busStops(lineCode: dir.lineCode, direction: dir.direction)) ?? []
                } else {
                    stops = (try? await RouteStopsProvider.allBusStops(route: foundRoute)) ?? []
                }
                await MainActor.run { [weak self] in
                    self?.routeStops = stops
                }
            }
        } else {
            // 2. Station-to-station corridor / stop search
            selectedRoute = nil
            selectedDirection = nil
            boardingStop = nil
            pickedStop = nil

            if let stn = GOStation.station(forStopCode: recent.fromCode) {
                corridorFrom = stn
            } else {
                corridorFrom = resolveStation(forCode: recent.fromCode)
            }
            corridorReachableCodes = nil
        }

        let mode: RouteServiceMode
        switch recent.modeRaw {
        case "trains": mode = .trains
        case "buses": mode = .buses
        default: mode = .both
        }

        serviceMode = .both
        commitRoute(
            fromCode: recent.fromCode,
            fromName: recent.fromName,
            toCode: recent.toCode,
            toName: recent.toName,
            mode: mode,
            routeLabel: recent.routeLabel
        )
    }

    /// Legacy overload for fromCode / toCode strings
    func startFromRecent(fromCode: String, toCode: String) {
        let fromName = RouteStopsProvider.name(forStopCode: fromCode)
        let toName = RouteStopsProvider.name(forStopCode: toCode)
        startFromRecent(ShellRecentSearch(
            fromCode: fromCode,
            fromName: fromName,
            toCode: toCode,
            toName: toName,
            routeCode: nil,
            routeName: nil,
            routeKind: nil,
            directionCode: nil,
            directionName: nil,
            modeRaw: "both",
            routeLabel: nil,
            timestamp: Date()
        ))
    }

    // MARK: Single-stop path

    /// "More" → find by stop. Clears any other path's leftover state.
    func beginStopPick() {
        ShellHaptics.selection()
        clearPlaces()
        withAnimation(Self.chainAnimation) {
            isEditingFrom = false
            result = nil
            selectedRoute = nil
            selectedDirection = nil
            routeStops = []
            boardingStop = nil
            corridorFrom = nil
            corridorReachableCodes = nil
            pickedStop = nil
            step = .stopPick
        }
        innerStopQuery = ""
        innerStopResults = []
        recomputeInnerStops("")
    }

    func selectStop(_ station: GOStation) {
        ShellHaptics.selection()
        pickedStop = station
        destinations = []
        if commitEditedFrom(code: station.stopCode, name: station.displayName) { return }
        withAnimation(Self.chainAnimation) {
            step = .stopDestination
        }
        Task { await loadDestinations(for: station) }
    }

    private func loadDestinations(for station: GOStation) async {
        isLoadingDestinations = true
        destinationsError = false
        destinations = []
        defer { isLoadingDestinations = false }
        let service = GOTransitService.shared
        do {
            // Wide daytime window so most reachable destinations show up.
            let response = try await service.getStopDestinations(
                stopCode: station.stopCode,
                from: "0000",
                to: "2359"
            )
            let lines = response.destinationLines
            // De-dupe by destination stop, keep the first line/direction for each.
            var seen = Set<String>()
            destinations = lines.filter { seen.insert($0.destinationStop).inserted }
        } catch {
            destinationsError = true
        }
    }

    func retryDestinations() {
        guard let pickedStop else { return }
        Task { await loadDestinations(for: pickedStop) }
    }

    // MARK: Corridor reachability guardrail

    /// Fetches the set of stop codes reachable from `station` so the To search
    /// in the corridor (From → To) path only ever offers real connections.
    ///
    /// Trains run the full length of their line, so every station sharing a
    /// line with the departure stop is reachable — not just the handful of
    /// trip-pattern termini `/Stop/Destinations` happens to return (e.g. from
    /// Brampton GO it only lists Georgetown/Kitchener/Mount Pleasant, the
    /// stops where some trips actually end, while Union/Bramalea/Malton/
    /// Weston — stations every Kitchener-line train also serves — were
    /// missing). Buses have no such "same line" guarantee since routes
    /// branch, so they still rely on that API as the real reachability source.
    private func loadCorridorReachability(for station: GOStation) {
        corridorReachableCodes = nil
        isLoadingCorridorReachability = true
        let stopCode = station.stopCode
        let trainLines = station.lines
        Task { [weak self] in
            defer { Task { @MainActor in self?.isLoadingCorridorReachability = false } }
            var codes = Set<String>()
            for lineCode in trainLines {
                codes.formUnion(GOStation.stations(forLine: lineCode).map { $0.stopCode.uppercased() })
            }
            let service = GOTransitService.shared
            if let response = try? await service.getStopDestinations(stopCode: stopCode, from: "0000", to: "2359") {
                codes.formUnion(response.destinationLines.map { $0.destinationStop.uppercased() })
            }
            codes.remove(stopCode.uppercased())
            await MainActor.run { [weak self] in
                guard let self, self.corridorFrom?.stopCode == stopCode else { return }
                self.corridorReachableCodes = codes
                self.recomputeInnerStops(self.innerStopQuery)
            }
        }
    }

    func selectDestination(_ line: StopDestinationLine) {
        guard let pickedStop else { return }
        ShellHaptics.selection()
        let toName = RouteStopsProvider.name(forStopCode: line.destinationStop)
        let mode: RouteServiceMode = GOLine.find(code: line.lineCode) != nil ? .trains : .both
        commitRoute(
            fromCode: pickedStop.stopCode,
            fromName: pickedStop.displayName,
            toCode: line.destinationStop,
            toName: toName,
            mode: mode,
            routeLabel: line.display
        )
    }

    // MARK: Inner stop search (corridor / single stop)

    func recomputeInnerStops(_ text: String) {
        let other = step == .corridorTo ? corridorFrom?.stopCode : (isEditingFrom ? result?.toCode : nil)
        // RAPTOR connects any two stops (changing trains, train to bus, walks),
        // so with it on, To lists every stop and station.
        let plansAnywhere = AppSettings.plansWithRaptor && step == .corridorTo
        let mode = plansAnywhere ? .both : serviceMode
        // Only gate the To side of a From → To corridor search — From itself
        // has no "reachable from" constraint yet, and other steps (stopPick)
        // don't use this reachability set at all.
        let reachable = step == .corridorTo && !plansAnywhere ? corridorReachableCodes : nil
        let query = SearchText.normalized(text)
        Task.detached(priority: .userInitiated) { [stopCatalog] in
            let hits: [GOStopEntry]
            if let reachable {
                // Build straight from the known-reachable set instead of
                // intersecting with the catalog's generic top-40 search cap.
                // That cap is a network-wide ranking (tier, then code length,
                // then name) — e.g. all 48 "Train & Bus Station" hubs outrank
                // all 24 pure "Train Station" hubs, so Union (uniquely a pure
                // "Train Station" in this directory) never made the top 40
                // for an untyped/blank query even though it's on every
                // Kitchener-line corridor. A reachable corridor is always a
                // small, known list, so there's no need for a cap here.
                hits = reachable
                    .compactMap { stopCatalog.entry(forCode: $0) }
                    .filter { $0.code != other }
                    .filter { entry in
                        switch mode {
                        case .trains: entry.kind.isRail
                        case .buses: entry.kind.servesBus
                        case .both: true
                        }
                    }
                    .filter { entry in
                        query.isEmpty
                            || SearchText.normalized(entry.name).contains(query)
                            || entry.code.lowercased() == query
                    }
                    .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
            } else {
                hits = stopCatalog.search(query: text, mode: mode, limit: 40)
                    .filter { $0.code != other }
            }
            await MainActor.run { self.innerStopResults = hits }
        }
    }

    // MARK: - Keyboard submission (Enter key)

    func submitEntry() {
        let q = SearchText.normalized(query)
        guard !q.isEmpty else { return }
        let norm = SearchText.normalized

        // 1. Exact route code match (e.g. "41", "lw", "12")
        if let exactRoute = routeResults.first(where: { $0.code.lowercased() == q }) {
            selectRoute(exactRoute)
            return
        }

        // 2. Exact stop code or name match
        if let exactStop = stopResults.first(where: { $0.code.lowercased() == q || norm($0.name) == q }) {
            beginCorridor(from: resolveStation(exactStop))
            return
        }

        // 3. Numeric queries strongly indicate a bus route (e.g. "41", "21")
        let isNumeric = q.allSatisfy { $0.isNumber }
        if isNumeric, let firstRoute = routeResults.first {
            selectRoute(firstRoute)
            return
        }

        // 4. Prefix match on route code or name
        if let prefixRoute = routeResults.first(where: { $0.code.lowercased().hasPrefix(q) || norm($0.name).hasPrefix(q) }) {
            selectRoute(prefixRoute)
            return
        }

        // 5. Prefix match on stop name or code
        if let prefixStop = stopResults.first(where: { $0.code.lowercased().hasPrefix(q) || norm($0.name).hasPrefix(q) }) {
            beginCorridor(from: resolveStation(prefixStop))
            return
        }

        // 6. Fallback to first available result
        if let firstRoute = routeResults.first {
            selectRoute(firstRoute)
        } else if let firstStop = stopResults.first {
            beginCorridor(from: resolveStation(firstStop))
        }
    }

    func submitRouteSearch() {
        let q = SearchText.normalized(query)
        guard !q.isEmpty else { return }
        if let exact = routeResults.first(where: { $0.code.lowercased() == q }) {
            selectRoute(exact)
        } else if let first = routeResults.first {
            selectRoute(first)
        }
    }

    func submitRouteBoarding() {
        let q = SearchText.normalized(routeStopQuery)
        guard !q.isEmpty else { return }
        let norm = SearchText.normalized
        let candidates = boardingCandidates
        if let exact = candidates.first(where: { $0.code.lowercased() == q || norm($0.name) == q }) {
            selectBoarding(exact)
        } else if let match = candidates.first(where: { norm($0.name).contains(q) || $0.code.lowercased().contains(q) }) {
            selectBoarding(match)
        } else if let first = candidates.first {
            selectBoarding(first)
        }
    }

    func submitRouteDestination() {
        let q = SearchText.normalized(routeStopQuery)
        guard !q.isEmpty else { return }
        let norm = SearchText.normalized
        let candidates = destinationCandidates
        if let exact = candidates.first(where: { $0.code.lowercased() == q || norm($0.name) == q }) {
            selectRouteDestination(exact)
        } else if let match = candidates.first(where: { norm($0.name).contains(q) || $0.code.lowercased().contains(q) }) {
            selectRouteDestination(match)
        } else if let first = candidates.first {
            selectRouteDestination(first)
        }
    }

    func submitCorridorFrom() {
        let q = innerStopQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return }
        if let exact = innerStopResults.first(where: { $0.code.lowercased() == q || $0.name.lowercased() == q }) {
            selectCorridorFrom(resolveStation(exact))
        } else if let first = innerStopResults.first {
            selectCorridorFrom(resolveStation(first))
        }
    }

    func submitCorridorTo() {
        let q = innerStopQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return }
        if let exact = innerStopResults.first(where: { $0.code.lowercased() == q || $0.name.lowercased() == q }) {
            selectCorridorTo(resolveStation(exact))
        } else if let first = innerStopResults.first {
            selectCorridorTo(resolveStation(first))
        }
    }

    func submitStopPick() {
        let q = innerStopQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return }
        if let exact = innerStopResults.first(where: { $0.code.lowercased() == q || $0.name.lowercased() == q }) {
            selectStop(resolveStation(exact))
        } else if let first = innerStopResults.first {
            selectStop(resolveStation(first))
        }
    }

    func resolveStation(_ entry: GOStopEntry) -> GOStation {
        // Trust the tapped entry's own kind. A bus terminal/stop can share a
        // code with a nearby rail station (same hub, different LocationCode
        // alias) — resolving purely by code would silently swap in the rail
        // station and turn a bus corridor into a train search. Only resolve via
        // the rail catalog when the entry itself is actually rail.
        guard entry.kind.isRail else {
            return .transient(code: entry.code, name: entry.name, locationType: entry.type)
        }
        return stopCatalog.resolveStation(forCode: entry.code)
            ?? .transient(code: entry.code, name: entry.name, locationType: entry.type)
    }

    func resolveStation(forCode code: String) -> GOStation {
        // Catalog-first: `stopCatalog.resolveStation` already prefers a non-rail
        // catalog entry over the ambiguous rail-alias lookup (bus terminal
        // sharing a legacy code with a nearby rail station). Checking
        // `GOStation.station(forStopCode:)` first here would bypass that and
        // silently resolve a bus terminal's code to the rail station.
        if let resolved = stopCatalog.resolveStation(forCode: code) {
            return resolved
        }
        if let st = GOStation.station(forStopCode: code) {
            return st
        }
        let name = RouteStopsProvider.name(forStopCode: code)
        return .transient(code: code, name: name, locationType: "4")
    }

    // MARK: Finish

    func finish(settings: AppSettings, navigation: AppShellNavigationModel) {
        guard let result else { return }
        // Only stash an override when the rider picked something other than today —
        // Routes already defaults to today, so this avoids an unnecessary reset.
        settings.pendingRouteServiceDate = Calendar.current.isDateInToday(selectedDate) ? nil : selectedDate
        navigation.openRoute(fromCode: result.fromCode, toCode: result.toCode, settings: settings)
        reset()
    }
}

// MARK: - View

struct ShellSearchOutcome: Equatable {
    enum Kind: Equatable {
        case results
        case none(reason: String)
    }
    let result: ShellAddRouteModel.ResultContext
    let kind: Kind

    var id: String {
        let state: String
        switch kind {
        case .results: state = "results"
        case .none(let reason): state = reason
        }
        return "\(result.fromCode)|\(result.toCode)|\(state)"
    }
}

/// Hides the map around the Search panel (and Buses) in replays: it draws the searched route. The map sits
/// behind the panel, so masking the map itself would black out the panel too.
/// Every tab: hides the map around the sheet in replays while it shows the rider.
struct ShellRiderMapReplayMask: ViewModifier {
    @EnvironmentObject private var mapController: ShellMapController
    @Environment(\.shellUsesWideLayout) private var usesWideLayout

    func body(content: Content) -> some View {
        content.modifier(ShellSearchMapReplayMask(isEnabled: mapController.hidesInReplay && !usesWideLayout))
    }
}

struct ShellSearchMapReplayMask: ViewModifier {
    let isEnabled: Bool

    func body(content: Content) -> some View {
        content
            .overlay(alignment: .top) { strip(width: 4000, height: 2000).offset(y: -2000) }
            .overlay(alignment: .leading) { strip(width: 2000, height: 4000).offset(x: -2000) }
            .overlay(alignment: .trailing) { strip(width: 2000, height: 4000).offset(x: 2000) }
            // Floating sheets leave a gap below them.
            .overlay(alignment: .bottom) { strip(width: 4000, height: 2000).offset(y: 2000) }
    }

    private func strip(width: CGFloat, height: CGFloat) -> some View {
        Color.clear
            .frame(width: width, height: height)
            .postHogMask(isEnabled)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

/// Logs how far riders get in Search. Steps only, never what was searched.
private struct ShellSearchAnalytics: ViewModifier {
    let step: ShellAddRouteModel.Step
    let isPresenting: Bool
    let isSearchFocused: Bool
    let outcome: ShellSearchOutcome?

    @State private var started = false
    @State private var abandoned = false
    @State private var lastOutcomeID: String?

    func body(content: Content) -> some View {
        content
            .onChange(of: isSearchFocused) { _, focused in if focused { start() } }
            .onChange(of: step) { oldStep, newStep in
                if newStep == .entry {
                    abandon(at: oldStep)
                    started = false
                    lastOutcomeID = nil
                    abandoned = false
                } else {
                    start()
                    abandoned = false
                    AppAnalytics.logEvent(.searchStepReached(step: newStep.analyticsName))
                }
            }
            .onChange(of: isPresenting) { _, presenting in if !presenting { abandon(at: step) } }
            .task(id: outcome?.id) {
                guard let outcome, outcome.id != lastOutcomeID else { return }
                // The list can pass through empty while loading; log once it settles.
                try? await Task.sleep(for: .seconds(1))
                guard !Task.isCancelled else { return }
                lastOutcomeID = outcome.id
                switch outcome.kind {
                case .results: AppAnalytics.logEvent(.searchResultsShown)
                case .none(let reason): AppAnalytics.logEvent(.searchNoResults(reason: reason))
                }
            }
    }

    private func start() {
        guard !started else { return }
        started = true
        AppAnalytics.logEvent(.searchStarted)
    }

    /// Left before reaching results.
    private func abandon(at step: ShellAddRouteModel.Step) {
        guard started, !abandoned, step != .result else { return }
        abandoned = true
        AppAnalytics.logEvent(.searchAbandoned(step: step.analyticsName))
    }
}

private extension ShellAddRouteModel.Step {
    var analyticsName: String {
        switch self {
        case .entry: "entry"
        case .routeSearch: "route_search"
        case .routeDirection: "route_direction"
        case .routeBoarding: "route_from"
        case .routeDestination: "route_to"
        case .corridorFrom: "stops_from"
        case .corridorTo: "stops_to"
        case .stopPick: "stop_pick"
        case .stopDestination: "stop_to"
        case .result: "results"
        case .place: "place"
        }
    }
}

struct ShellAddRouteFlow: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var navigation: AppShellNavigationModel
    /// Set in the iPhone Duo panel, where Settings lives in the vertical bar instead.
    @Environment(\.shellTabPanelWidth) private var panelWidth
    /// Side panel (iPad, open iPhone Duo) only: hides the panel, from a button beside the header controls.
    @Environment(\.shellPanelCollapseAction) private var collapsePanel
    /// The map shows its own Settings button while the sheet is below full height.
    @Environment(\.shellSettingsOnMap) private var settingsOnMap
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @EnvironmentObject private var mapController: ShellMapController
    @StateObject private var model = ShellAddRouteFlowPrewarm.takeModel()
    @StateObject private var routeViewModel = ShellAddRouteFlowPrewarm.takeRouteViewModel()
    @ObservedObject private var tracker = TrainTrackingManager.shared
    @ObservedObject private var ads = AdsManager.shared
    @StateObject private var places = PlaceSearchService()
    @StateObject private var location = LocationManager()
    @FocusState private var searchFocused: Bool
    @State private var now = Date()
    @State private var busMapPaths: [String: [CLLocationCoordinate2D]] = [:]

    private static let initialPageSize = 6
    private static let pageStepSize = 6

    @State private var displayedTripCount: Int = 6

    /// Whether the rider may use the trip planner (free during grace, then Pro).
    private var hasTripPlanner: Bool {
        entitlementManager.hasAccess(to: .tripPlanner)
    }

    /// Opens a bus route handed over from elsewhere (station Buses tab).
    private func consumePendingBusRoute() {
        guard let code = navigation.pendingBusRouteCode else { return }
        navigation.pendingBusRouteCode = nil
        Task { @MainActor in
            // Let the closing station sheet finish so the paywall (free riders) can present.
            try? await Task.sleep(for: .milliseconds(450))
            guard gateTripPlanner() else { return }
            await model.prepare()
            let base = String(code.prefix(while: \.isNumber))
            let catalog = ShellRouteCatalog.shared
            guard let entry = catalog.entry(forCode: code, kind: .bus)
                ?? catalog.entry(forCode: base, kind: .bus) else { return }
            model.selectRoute(entry)
        }
    }

    /// Gate a trip-planning interaction. Returns `false` (and shows the paywall)
    /// for free riders — the Search tab itself stays open so Settings is reachable.
    @discardableResult
    private func gateTripPlanner() -> Bool {
        guard hasTripPlanner else {
            searchFocused = false
            ShellHaptics.selection()
            entitlementManager.presentPaywall(source: .tripPlanner, bypassSessionLimit: true)
            return false
        }
        return true
    }

    var body: some View {
        content
            .overlay {
                // Rows scroll on under the tab bar, past this view's own bounds.
                Color.clear
                    .postHogMask(hidesSearchInReplay)
                    .padding(.bottom, -200)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
            .background(ShellTheme.sheetBackground)
            .shellPinnedHeader {
                if usesPlacesDesign, showsPlacesHeader { placesHeader } else { header }
            }
            .environment(\.usesSearchBusBadgeColors, true)
            .navigationBarHidden(true)
            .onAppear {
                now = Date()
                // Let the tab's first frame commit before the catalogs, results
                // schedule and map camera update run.
                Task { @MainActor in
                    await Task.yield()
                    if navigation.isPresentingFindTab {
                        await model.prepare()
                    }
                }
                Task { @MainActor in
                    await Task.yield()
                    if model.step == .result {
                        syncResultsSchedule()
                    }
                    updateMapForCurrentState()
                }
            }
            .onChange(of: navigation.isPresentingFindTab) { _, presenting in
                if presenting { updateMapForCurrentState() }
            }
            .onChange(of: navigation.pendingBusRouteCode) { _, _ in consumePendingBusRoute() }
            .task { consumePendingBusRoute() }
            .onChange(of: entitlementManager.isProActive) { _, isPro in
                if isPro {
                    routeViewModel.restartLoadTrips(forceScheduleRefresh: true)
                }
            }
            .task(id: ResultMapTaskID(legs: resultMapLegs, isVisible: navigation.isPresentingFindTab)) { await loadResultMap() }
            .onScheduleResume { previous, current in
                now = current
                let day = ScheduleResumePolicy.serviceDate(selected: model.selectedDate,
                    previouslyActiveAt: previous, now: current)
                // Assign the VM date before the published model date to prevent
                // its onChange handler from launching a second request.
                let time = model.tripTime.current(at: current)
                let shownDay = time == .now ? day : time.serviceDay(now: current)
                routeViewModel.selectedServiceDate = shownDay
                model.selectedDate = shownDay
                if time != model.tripTime { model.setTripTime(time) }
                if model.step == .result {
                    Task { await routeViewModel.refreshAfterResume(previouslyActiveAt: previous, now: current) }
                }
            }
            .onReceive(Timer.publish(every: 30, on: .main, in: .common).autoconnect()) { tick in
                now = tick
            }
            .onChange(of: model.query) { _, newValue in
                model.recomputeSearch(newValue)
                places.search(model.step == .entry ? newValue : "")
                updateMapForCurrentState()
            }
            .onChange(of: model.innerStopQuery) { _, newValue in
                model.recomputeInnerStops(newValue)
                places.search(newValue)
            }
            .onChange(of: model.routeStops) { _, _ in
                updateMapForCurrentState()
            }
            .onChange(of: model.step) { _, newStep in
                if newStep == .result {
                    syncResultsSchedule()
                }
                if newStep == .corridorFrom || newStep == .corridorTo { places.search(model.innerStopQuery) }
                focusActiveField(newStep)
                updateMapForCurrentState()
            }
            .onChange(of: model.selectedRoute) { _, _ in
                updateMapForCurrentState()
            }
            .onChange(of: model.corridorFrom) { _, _ in
                updateMapForCurrentState()
            }
            .onChange(of: model.pickedStop) { _, _ in
                updateMapForCurrentState()
            }
            .onChange(of: model.result) { oldResult, newResult in
                displayedTripCount = Self.initialPageSize
                // Swapping or editing From on the results step changes the route
                // without changing the step, so reload here. A first commit
                // (nil → result) is loaded by the step change instead.
                if model.step == .result, oldResult != nil, newResult != nil {
                    syncResultsSchedule()
                }
                updateMapForCurrentState()
            }
            .onChange(of: model.serviceMode) { _, _ in
                if model.step == .result {
                    displayedTripCount = Self.initialPageSize
                    routeViewModel.applyServiceMode(model.serviceMode)
                }
            }
            .onChange(of: model.selectedDate) { _, newDate in
                displayedTripCount = Self.initialPageSize
                if model.step == .result {
                    if !Calendar.current.isDate(routeViewModel.selectedServiceDate, inSameDayAs: newDate) {
                        routeViewModel.setSelectedServiceDate(newDate)
                    }
                }
            }
            .onChange(of: navigation.isPresentingFindTab) { _, presenting in
                if presenting {
                    now = Date()
                    Task { await model.prepare() }
                    if model.step == .result {
                        // Live times refresh; the day's timetable stays cached.
                        // Forcing here wiped every corridor cache on each reopen.
                        routeViewModel.restartLoadTrips()
                    }
                } else {
                    routeViewModel.stopAutoRefresh()
                }
            }
            .onChange(of: location.userLocation) { _, point in
                guard point != nil, model.wantsCurrentLocation, let here = currentPlace else { return }
                model.wantsCurrentLocation = false
                Task { await model.choose(here, isFrom: true) }
            }
            .onChange(of: settings.debugPlacesSearchDesign) { _, _ in model.reset() }
            .onChange(of: model.tripTime) { _, _ in
                displayedTripCount = Self.initialPageSize
                if model.step == .result { Task { await model.improveStops() } }
            }
            .onChange(of: model.isChoosingStops) { _, choosing in
                if !choosing, model.step == .result { syncResultsSchedule() }
            }
            .task(id: accessTaskID) { await loadAccessRoutes() }
            .sheet(isPresented: $isFiltering) {
                ShellSearchFilterSheet(model: model)
                    .environmentObject(settings)
                    .appPreferredColorScheme()
            }
            .sheet(isPresented: $isChoosingTime) {
                ShellTripTimeSheet(current: model.tripTime, findsTrips: model.step == .result) { model.setTripTime($0) }
                    .appPreferredColorScheme()
            }
            .onChange(of: searchFocused) { _, focused in
                if focused, hasTripPlanner, usesPlacesDesign { navigation.prefersLargeHomeSheet = true }
                // Tapping the search field is a trip-planner interaction — gate it
                // for free riders.
                if focused, !hasTripPlanner {
                    gateTripPlanner()
                }
            }
            .onChange(of: displayedTrips.count) { oldCount, newCount in
                if oldCount == 0 && newCount > 0 {
                    displayedTripCount = max(Self.initialPageSize, min(displayedTripCount, newCount))
                } else if newCount > displayedTripCount && displayedTripCount < Self.initialPageSize {
                    displayedTripCount = min(Self.initialPageSize, newCount)
                }
            }
            .modifier(ShellSearchMapReplayMask(isEnabled: hidesSearchInReplay))
            .modifier(ShellSearchAnalytics(step: model.step, isPresenting: navigation.isPresentingFindTab,
                                           isSearchFocused: searchFocused && hasTripPlanner, outcome: searchOutcome))
    }

    /// Searches stay out of session replays, so the app doesn't collect search history.
    /// Progress through Search comes from the step events instead.
    private var hidesSearchInReplay: Bool {
        navigation.isPresentingFindTab && (model.step != .entry || !model.query.isEmpty)
    }

    /// What the results screen settled on. `nil` while searching; mirrors `resultView`.
    private var searchOutcome: ShellSearchOutcome? {
        guard model.step == .result, let result = model.result, hasRequestedResults,
              // A hub's bus and rail codes can resolve to one station, so compare stations.
              routeViewModel.fromStation.stopCode == model.resolveStation(forCode: result.fromCode).stopCode,
              routeViewModel.toStation.stopCode == model.resolveStation(forCode: result.toCode).stopCode else { return nil }
        let kind: ShellSearchOutcome.Kind
        if !displayedTrips.isEmpty {
            kind = .results
        } else if routeViewModel.isLoading || routeViewModel.isSearchingTrips {
            return nil
        } else if routeViewModel.serviceDateNotice != nil {
            kind = .none(reason: "no_service_that_day")
        } else if directOnlyHidesAllTrips {
            kind = .none(reason: "direct_only_filter")
        } else {
            kind = .none(reason: routeViewModel.error == nil ? "no_trips" : "schedule_error")
        }
        return ShellSearchOutcome(result: result, kind: kind)
    }

    private var activeSearchQuery: String {
        switch model.step {
        case .entry, .routeSearch:
            return model.query
        case .routeBoarding, .routeDestination:
            return model.routeStopQuery
        case .corridorFrom, .corridorTo, .stopPick:
            return model.innerStopQuery
        default:
            return ""
        }
    }

    private func accessSeconds(_ endpoint: SearchPlaceEndpoint?) -> TimeInterval {
        usesPlacesDesign ? TimeInterval(endpoint?.access.minutes ?? 0) * 60 : 0
    }

    private var accessTaskID: String {
        guard navigation.isPresentingFindTab, model.step == .result, !model.isChoosingStops else { return "" }
        return [model.fromEndpoint, model.toEndpoint].map { $0.map { "\($0.place.id)>\($0.stop.id)" } ?? "" }.joined(separator: "|")
    }

    private static func coordinate(_ place: SearchPlace) -> CLLocationCoordinate2D {
        .init(latitude: place.latitude, longitude: place.longitude)
    }

    private static func stopCoordinate(_ endpoint: SearchPlaceEndpoint) -> CLLocationCoordinate2D? {
        endpoint.stopLocation.map { .init(latitude: $0.latitude, longitude: $0.longitude) }
    }

    /// The walk or drive at each end: drawn straight at once, then along the streets.
    private func loadAccessRoutes() async {
        accessPaths = [:]
        rankedStops = [:]
        guard !accessTaskID.isEmpty else { return updateMapForCurrentState() }
        for isFrom in [true, false] {
            guard let endpoint = isFrom ? model.fromEndpoint : model.toEndpoint, let stop = Self.stopCoordinate(endpoint) else { continue }
            let place = Self.coordinate(endpoint.place)
            accessPaths[isFrom] = isFrom ? [place, stop] : [stop, place]
        }
        updateMapForCurrentState()
        for isFrom in [true, false] {
            guard let endpoint = isFrom ? model.fromEndpoint : model.toEndpoint, let path = accessPaths[isFrom], path.count >= 2,
                  let route = await PlaceAccessRoute.load(from: path[0], to: path[path.count - 1], mode: endpoint.access.mode),
                  !Task.isCancelled else { continue }
            accessPaths[isFrom] = route.coordinates
            model.setAccessMinutes(route.minutes, isFrom: isFrom)
        }
        guard !Task.isCancelled else { return }
        updateMapForCurrentState()
        for isFrom in [true, false] where (isFrom ? model.fromEndpoint : model.toEndpoint) != nil {
            let ranked = await model.rankedStops(isFrom: isFrom)
            guard !Task.isCancelled else { return }
            rankedStops[isFrom] = ranked
        }
    }

    private func accessSegment(_ isFrom: Bool) -> SearchJourneyMap.Segment? {
        guard let path = accessPaths[isFrom], path.count >= 2, let endpoint = isFrom ? model.fromEndpoint : model.toEndpoint else { return nil }
        return .init(id: isFrom ? "access" : "egress", coordinates: path, lineCode: nil,
                     walking: endpoint.access.mode == .walk, riding: endpoint.access.mode == .ride)
    }

    private struct ResultMapTaskID: Hashable {
        let legs: [GoViewModel.JourneyLeg]
        let isVisible: Bool
    }

    private var resultMapLegs: [GoViewModel.JourneyLeg] {
        guard let result = model.result, let trip = displayedTrips.first else { return [] }
        return SearchJourneyMap.legs(trip: trip,
            from: model.resolveStation(forCode: result.fromCode), to: model.resolveStation(forCode: result.toCode))
    }

    private func loadResultMap() async {
        busMapPaths = [:]
        updateMapForCurrentState()
        let requests = resultMapLegs.compactMap { leg -> GOBusMapGeometry.Request? in
            guard leg.mode == .bus, let number = leg.tripNumber, let line = leg.lineCode,
                  let date = leg.departDate, let from = leg.boardStopCode, let to = leg.alightStopCode else { return nil }
            return .init(id: leg.id, number: number, line: line, date: date, from: from, to: to)
        }
        guard navigation.isPresentingFindTab, !requests.isEmpty,
              let paths = try? await GOBusGTFSSchedule.shared.mapPaths(for: requests), !Task.isCancelled else { return }
        busMapPaths = paths
        updateMapForCurrentState()
    }

    private func updateMapForCurrentState() {
        guard navigation.isPresentingFindTab else { return }
        // 1. Result state (From -> To chosen)
        if let result = model.result {
            let fromStation = model.resolveStation(forCode: result.fromCode)
            let toStation = model.resolveStation(forCode: result.toCode)

            mapController.showSearchJourney(
                legs: resultMapLegs, from: fromStation, to: toStation, busPaths: busMapPaths,
                access: accessSegment(true), egress: accessSegment(false),
                startLabel: model.fromEndpoint?.place.name, endLabel: model.toEndpoint?.place.name
            )
            return
        }

        // 2. Route chosen (e.g. Lakeshore West or Bus line 36)
        if let route = model.selectedRoute {
            if route.kind == .train {
                let coords = GORailTrackShapes.primaryLineCoordinates(forLine: route.code)
                if coords.count >= 2 {
                    mapController.lineMode = .custom
                    mapController.customLineCodes = [route.code]
                    mapController.setFocusPath(coords, lineCode: route.code)
                    return
                }
            } else {
                mapController.lineMode = .custom
                mapController.customLineCodes = [] // Hide train lines for bus route!
                let run = Self.directionRuns(model.routeStops).max { $0.count < $1.count } ?? []
                let coords = Self.coordinates(for: run)
                if coords.count >= 2 {
                    mapController.setFocusPath(coords, lineCode: route.code)
                    return
                }
            }
        }

        // 3. Single station / From stop chosen
        if let from = model.corridorFrom {
            mapController.lineMode = .custom
            mapController.customLineCodes = Set(from.lines)
            if from.hasCoordinates {
                let c = CLLocationCoordinate2D(latitude: from.latitude, longitude: from.longitude)
                if CLLocationCoordinate2DIsValid(c) {
                    mapController.setFocusPath([], lineCode: nil)
                    mapController.center(on: c, label: from.routeHeadlineName)
                    return
                }
            }
        }
        if let picked = model.pickedStop {
            mapController.lineMode = .custom
            mapController.customLineCodes = Set(picked.lines)
            if picked.hasCoordinates {
                let c = CLLocationCoordinate2D(latitude: picked.latitude, longitude: picked.longitude)
                if CLLocationCoordinate2DIsValid(c) {
                    mapController.setFocusPath([], lineCode: nil)
                    mapController.center(on: c, label: picked.routeHeadlineName)
                    return
                }
            }
        }

        // 4. Searching: user has typed in search box
        let query = activeSearchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        if !query.isEmpty {
            // Check if query matches a train line
            if let matchedLine = GOLine.all.first(where: {
                $0.code.caseInsensitiveCompare(query) == .orderedSame ||
                SearchText.matches($0.name, query: query)
            }) {
                mapController.lineMode = .custom
                mapController.customLineCodes = [matchedLine.code]
                let coords = GORailTrackShapes.primaryLineCoordinates(forLine: matchedLine.code)
                if coords.count >= 2 {
                    mapController.setFocusPath(coords, lineCode: matchedLine.code)
                }
                return
            }

            // Check if query matches a station
            if let station = GOStation.all.first(where: {
                SearchText.matches($0.displayName, query: query) ||
                $0.stopCode.caseInsensitiveCompare(query) == .orderedSame
            }), station.hasCoordinates {
                mapController.lineMode = .custom
                mapController.customLineCodes = Set(station.lines)
                mapController.setFocusPath([], lineCode: nil)
                let c = CLLocationCoordinate2D(latitude: station.latitude, longitude: station.longitude)
                if CLLocationCoordinate2DIsValid(c) {
                    mapController.center(on: c, label: station.routeHeadlineName)
                }
                return
            }

            // If it's a numeric query for a bus route (e.g. "36"), suppress rail lines
            if Int(query) != nil {
                mapController.lineMode = .custom
                mapController.customLineCodes = []
                mapController.setFocusPath([], lineCode: nil)
                return
            }
        }

        // 5. Default entry state with no search query: clear focus and show default map
        if model.step == .entry && model.query.isEmpty {
            mapController.setFocusPath([], lineCode: nil)
            mapController.lineMode = .myTrains
            mapController.fitNetwork()
        }
    }

    /// `RouteStopsProvider.allBusStops` concatenates each direction's pattern; a drop
    /// in `order` marks where the next direction starts.
    private static func directionRuns(_ stops: [RouteStop]) -> [[RouteStop]] {
        var runs: [[RouteStop]] = []
        for stop in stops {
            if let last = runs.last?.last, stop.order > last.order {
                runs[runs.count - 1].append(stop)
            } else {
                runs.append([stop])
            }
        }
        return runs
    }

    private static func coordinates(for stops: [RouteStop]) -> [CLLocationCoordinate2D] {
        stops.compactMap { stop in
            guard let stn = GOStopSearchCatalog.shared.resolveStation(forCode: stop.code),
                  stn.hasCoordinates else { return nil }
            let c = CLLocationCoordinate2D(latitude: stn.latitude, longitude: stn.longitude)
            return CLLocationCoordinate2DIsValid(c) ? c : nil
        }
    }

    @State private var hasRequestedResults = false
    @State private var isChoosingTime = false
    @State private var isFiltering = false
    @State private var rankedStops: [Bool: [PlaceTripPlanner.Ranked]] = [:]
    @State private var accessPaths: [Bool: [CLLocationCoordinate2D]] = [:]
    @AppStorage(SearchTripRowStyle.storageKey) private var storedTripRowStyle = SearchTripRowStyle.blend.rawValue
    private var tripRowStyle: SearchTripRowStyle { SearchTripRowStyle(rawValue: storedTripRowStyle) ?? .blend }

    private func syncResultsSchedule() {
        // The stops may be about to change.
        guard let result = model.result, !model.isChoosingStops else { return }
        let from = model.resolveStation(forCode: result.fromCode)
        let to = model.resolveStation(forCode: result.toCode)
        // The step and result changes can both ask for the same route; don't restart its load.
        if routeViewModel.isLoading,
           routeViewModel.fromStation.stopCode == from.stopCode,
           routeViewModel.toStation.stopCode == to.stopCode { return }
        // Search the selected mode so a bus cannot mask the next train's service day.
        routeViewModel.configureInitialServiceMode(model.serviceMode)
        let lineCode: String? = {
            if let selectedRoute = model.selectedRoute {
                return selectedRoute.code
            }
            if let label = result.routeLabel, let firstToken = label.split(separator: " ").first {
                return String(firstToken)
            }
            return nil
        }()
        routeViewModel.setSelectedServiceDate(model.selectedDate)
        routeViewModel.selectRoute(from: from, to: to, lineCode: lineCode)
        hasRequestedResults = true
    }

    // MARK: Header — chained fields

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 10) {
                if model.step != .entry {
                    resetButton
                        .transition(.asymmetric(
                            insertion: .move(edge: .leading).combined(with: .opacity),
                            removal: .move(edge: .leading).combined(with: .opacity)
                        ))
                }

                VStack(alignment: .leading, spacing: 3) {
                    if usesPlacesDesign {
                        tripTimeButton
                    } else {
                        ShellCompactServiceDatePicker(
                            selection: $model.selectedDate,
                            isLocked: !entitlementManager.hasAccess(to: .datePicker),
                            onLocked: { entitlementManager.presentPaywall(source: .datePicker, bypassSessionLimit: true) }
                        ) {
                            ShellServiceDateChevronLabel(date: model.selectedDate)
                        }
                    }

                    Text("Find Route")
                        .font(.system(size: 28, weight: .bold))
                        .foregroundStyle(ShellTheme.primaryText)

                    HStack(alignment: .center, spacing: 10) {
                        serviceModeToggle
                        Spacer(minLength: 0)
                        // Hidden while Settings is open, so it doesn't read as a second way in.
                        if panelWidth == nil && !settingsOnMap {
                            ShellHiddenWhileSettingsOpen { settingsButton.shellClearsStatusColumn() }
                        }
                        if let collapsePanel { ShellPanelCollapseButton(action: collapsePanel) }
                    }
                    .padding(.top, 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            chainedFieldRow
                .postHogMask(hidesSearchInReplay)
        }
        .padding(.horizontal, ShellTheme.horizontalPadding)
        .shellTabHeaderTopPadding()
        .padding(.bottom, ShellTheme.sheetHeaderBottomPadding)
        .background {
            ShellSheetChromeFadeBackground()
                .ignoresSafeArea(edges: .top)
        }
    }

    private var resetButton: some View {
        Button {
            ShellHaptics.selection()
            withAnimation(ShellAddRouteModel.chainAnimation) {
                model.reset()
            }
        } label: {
            Image(systemName: "xmark")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(ShellTheme.primaryText)
                .frame(width: 44, height: 44)
                .shellGlassCircle()
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Clear search")
    }

    private var settingsButton: some View {
        Button {
            ShellHaptics.selection()
            navigation.isPresentingSettings = true
        } label: {
            Image(systemName: "gear")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(ShellTheme.primaryText)
                .frame(width: 44, height: 44)
                .shellGlassCircle()
        }
        .buttonStyle(.plain)
        .layoutPriority(1)
        .accessibilityLabel("Settings")
    }

    // MARK: Chained field row

    private var chainedFieldRow: some View {
        GeometryReader { geometry in
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        if let route = model.selectedRoute {
                            routeChainChip(route)
                        }
                        if let direction = model.selectedDirection, showsDirectionChip {
                            chainChip(id: "direction", action: model.editDirection) {
                                Text(direction.directionName)
                            }
                        }
                        // Each field keeps its slot: editing From types in From's
                        // place (before To) instead of jumping to the end of the row.
                        if activeFieldSlot == .from {
                            activeChainField
                                .id("activeField")
                        } else if let fromText = fromChipText {
                            chainChip(id: "from", action: model.editFrom) {
                                Text(fromText)
                            }
                        }
                        if showsCorridorSwap {
                            corridorSwapButton
                        }
                        if let toText = toChipText {
                            chainChip(id: "to", action: model.editTo) {
                                Text(toText)
                            }
                        }
                        if activeFieldSlot == .trailing {
                            activeChainField
                                .id("activeField")
                        }
                    }
                    .frame(minWidth: geometry.size.width, alignment: .leading)
                    .padding(.vertical, 2)
                }
                .scrollBounceBehavior(.basedOnSize)
                .onChange(of: model.step) { _, _ in
                    // No anchor: scroll only as far as needed to reveal the field, so
                    // tapping a chip that's already visible doesn't shift the row.
                    withAnimation(ShellAddRouteModel.chainAnimation) {
                        proxy.scrollTo("activeField")
                    }
                }
            }
        }
        .frame(height: 54)
    }

    private enum ActiveFieldSlot { case from, trailing }

    /// Where the live text field sits. Departure steps take the From slot so the
    /// To chip stays to its right; every other step types at the end of the chain.
    private var activeFieldSlot: ActiveFieldSlot {
        switch model.step {
        case .routeBoarding, .corridorFrom, .stopPick: return .from
        default: return .trailing
        }
    }

    /// Only meaningful for buses with more than one direction/variant.
    private var showsDirectionChip: Bool {
        (model.selectedRoute?.directions.count ?? 0) > 1
            && [.routeBoarding, .routeDestination, .result].contains(model.step)
    }

    private var fromChipText: String? {
        if let boarding = model.boardingStop, [.routeDestination, .result].contains(model.step) {
            return boarding.name
        }
        if let from = model.corridorFrom, [.corridorTo, .result].contains(model.step) {
            return model.fromEndpoint?.place.name ?? from.displayName
        }
        if let stop = model.pickedStop, [.stopDestination, .result].contains(model.step) {
            return stop.displayName
        }
        return nil
    }

    private var toChipText: String? {
        guard model.step == .result || model.isEditingFrom, let result = model.result else { return nil }
        return model.toEndpoint?.place.name ?? result.toName
    }

    /// Only the stops-based corridor path (From → To) has a symmetric swap —
    /// a route-number or single-stop result isn't a simple reversible pair.
    private var showsCorridorSwap: Bool {
        model.step == .result && model.result != nil
            && model.selectedRoute == nil && model.pickedStop == nil
    }

    /// Matches the swap arrow on the Routes tab's From/To row (`ShellFromToSelectorRow`)
    /// so reversing a just-searched trip feels consistent across the app.
    private var corridorSwapButton: some View {
        Button {
            model.swapCorridorResult()
        } label: {
            Image(systemName: "arrow.left.arrow.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(ShellTheme.primaryText)
                .frame(width: 36, height: 36)
                .shellGlassCircle()
        }
        .buttonStyle(.plain)
        .id("corridorSwap")
        .accessibilityLabel("Swap departure and destination")
    }

    /// Interactive route chip that shows a contextual menu on tap rather than restarting the flow.
    private func routeChainChip(_ route: ShellRouteEntry) -> some View {
        RouteChainMenuChip(route: route, showsLogo: usesPlacesDesign) { selected in
            model.selectRoute(selected)
        }
        .equatable()
    }

    /// The live text field for whatever the rider is entering right now — empty
    /// (`EmptyView`) on picker-only steps (direction / stop destination / result).
    @ViewBuilder
    private var activeChainField: some View {
        switch model.step {
        case .place:
            chainChip(id: "place", action: { withAnimation(ShellAddRouteModel.chainAnimation) { model.reset() } }) {
                Text(verbatim: model.shownPlace?.name ?? "")
            }
        case .entry:
            chainActiveField(
                placeholder: "Route, stop, or place",
                text: $model.query,
                keyboard: .default,
                onSubmit: model.submitEntry
            )
        case .routeSearch:
            chainActiveField(
                placeholder: "Route or line number",
                text: $model.query,
                keyboard: .numbersAndPunctuation,
                onSubmit: model.submitRouteSearch
            )
        case .routeBoarding:
            chainActiveField(
                placeholder: "Departure stop",
                text: $model.routeStopQuery,
                onSubmit: model.submitRouteBoarding
            )
        case .routeDestination:
            chainActiveField(
                placeholder: "Arrival stop",
                text: $model.routeStopQuery,
                onSubmit: model.submitRouteDestination
            )
        case .corridorFrom:
            chainActiveField(
                placeholder: "Departure stop",
                text: $model.innerStopQuery,
                onSubmit: model.submitCorridorFrom
            )
        case .corridorTo:
            chainActiveField(
                placeholder: "Arrival stop",
                text: $model.innerStopQuery,
                onSubmit: model.submitCorridorTo
            )
        case .stopPick:
            chainActiveField(
                placeholder: "Stop",
                text: $model.innerStopQuery,
                onSubmit: model.submitStopPick
            )
        case .routeDirection, .stopDestination, .result:
            EmptyView()
        }
    }

    /// A resolved field, shrunk to hug its content. Tap to jump back and edit it.
    private func chainChip<Content: View>(
        id: String,
        action: @escaping () -> Void,
        @ViewBuilder content: () -> Content
    ) -> some View {
        Button(action: action) {
            content()
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(ShellTheme.primaryText)
                .lineLimit(1)
                .truncationMode(.tail)
                .fixedSize(horizontal: true, vertical: false)
                .padding(.horizontal, 10)
                .frame(height: 50)
                .background(ShellTheme.fieldBackground, in: Capsule())
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: true, vertical: false)
        .layoutPriority(1)
        .id(id)
        .transition(.asymmetric(
            insertion: .move(edge: .trailing).combined(with: .opacity),
            removal: .opacity
        ))
    }

    /// The one growing field — flexes into whatever width the committed chips
    /// leave behind. It never takes focus on its own; the keyboard waits for a tap.
    private func chainActiveField(
        placeholder: String,
        text: Binding<String>,
        keyboard: UIKeyboardType = .default,
        onSubmit: (() -> Void)? = nil
    ) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(ShellTheme.tertiaryText)

            TextField(LocalizedStringKey(placeholder), text: text)
                .postHogMask()
                .font(.system(size: 16, weight: .medium))
                .foregroundStyle(ShellTheme.primaryText)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.words)
                .keyboardType(keyboard)
                .submitLabel(.search)
                .focused($searchFocused)
                .onSubmit {
                    onSubmit?()
                }

            if !text.wrappedValue.isEmpty {
                Button { text.wrappedValue = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 15))
                        .foregroundStyle(ShellTheme.tertiaryText)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear")
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 50)
        .background(ShellTheme.fieldBackground, in: Capsule())
        .frame(minWidth: 140, maxWidth: .infinity)
        .transition(.asymmetric(
            insertion: .move(edge: .trailing).combined(with: .opacity),
            removal: .opacity
        ))
        .id(placeholder)
    }

    /// Editable date chip — shown once From + To are both resolved.
    /// Defaults to today; picking another date carries
    /// through to the Routes board via `settings.pendingRouteServiceDate`.

    // MARK: All / Buses / Trains scope toggle (glass segment)

    private var serviceModeToggle: some View {
        HStack(spacing: 2) {
            serviceModeSegment(.both, title: "All")
            serviceModeSegment(.buses, title: "Buses")
            serviceModeSegment(.trains, title: "Trains")
        }
        .animation(ShellAddRouteModel.chainAnimation, value: model.serviceMode)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Service type")
    }

    @ViewBuilder
    private func serviceModeSegment(_ mode: RouteServiceMode, title: String) -> some View {
        let isActive = model.serviceMode == mode
        Button {
            model.setServiceMode(mode)
        } label: {
            Group {
                if isActive {
                    Text(LocalizedStringKey(title))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(ShellTheme.primaryText)
                        .padding(.horizontal, 16)
                        .frame(height: 34)
                        .shellGlassCapsule()
                } else {
                    Text(LocalizedStringKey(title))
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(ShellTheme.secondaryText)
                        .padding(.horizontal, 16)
                        .frame(height: 34)
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isActive ? .isSelected : [])
    }

    // MARK: Recents

    /// Structured recent searches from settings, falling back to legacy recent keys.
    private var recentSearches: [ShellRecentSearch] {
        if !settings.shellRecentSearches.isEmpty {
            return Array(settings.shellRecentSearches.prefix(6))
        }
        var seen = Set<String>()
        return settings.recentRouteKeys.prefix(12).compactMap { key -> ShellRecentSearch? in
            let parts = key.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
            guard parts.count >= 2, !parts[0].isEmpty, !parts[1].isEmpty else { return nil }
            let id = "\(parts[0])|\(parts[1])"
            guard seen.insert(id).inserted else { return nil }
            return ShellRecentSearch(
                fromCode: parts[0],
                fromName: RouteStopsProvider.name(forStopCode: parts[0]),
                toCode: parts[1],
                toName: RouteStopsProvider.name(forStopCode: parts[1]),
                routeCode: nil,
                routeName: nil,
                routeKind: nil,
                directionCode: nil,
                directionName: nil,
                modeRaw: "both",
                routeLabel: nil,
                timestamp: Date()
            )
        }
        .prefix(6)
        .map { $0 }
    }

    // MARK: Content

    @ViewBuilder
    private var content: some View {
        switch model.step {
        case .entry where usesPlacesDesign, .corridorFrom where usesPlacesDesign, .corridorTo where usesPlacesDesign:
            placesList
        case .place:
            placePage
        case .entry, .routeSearch:
            unifiedSearch
        case .routeDirection:
            directionList
        case .routeBoarding, .routeDestination:
            routeStopList
        case .corridorFrom, .corridorTo, .stopPick:
            innerStopList
        case .stopDestination:
            destinationList
        case .result:
            resultView
        }
    }

    // MARK: Places

    /// New design: the field being filled gets the keyboard once it has slid in.
    private func focusActiveField(_ step: ShellAddRouteModel.Step) {
        guard usesPlacesDesign, hasTripPlanner,
              [.routeBoarding, .routeDestination, .corridorFrom, .corridorTo].contains(step) else { return }
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            // Choosing a place passes through these steps; only stop on one that stays.
            guard model.step == step, navigation.isPresentingFindTab, !model.wantsCurrentLocation else { return }
            searchFocused = true
        }
    }

    private var usesPlacesDesign: Bool { settings.usesPlacesSearchDesign }

    private var showsPlacesHeader: Bool { model.step != .routeSearch && model.step != .routeDirection && model.step != .stopPick && model.step != .stopDestination }

    private var hasLocationAccess: Bool {
        location.authorizationStatus == .authorizedWhenInUse || location.authorizationStatus == .authorizedAlways
    }

    private var currentPlace: SearchPlace? {
        guard hasLocationAccess, let point = location.userLocation else { return nil }
        return SearchPlace(name: String(localized: "Current location"), address: "",
                           latitude: point.coordinate.latitude, longitude: point.coordinate.longitude)
    }

    private var placesHeader: some View {
        ShellPlacesSearchHeader(
            model: model,
            focus: $searchFocused,
            showsSettings: panelWidth == nil && !settingsOnMap,
            collapsePanel: collapsePanel,
            onSubmit: submitPlaces,
            onSwap: model.swapCorridorResult,
            onClose: {
                ShellHaptics.selection()
                searchFocused = false
                withAnimation(ShellAddRouteModel.chainAnimation) { model.reset() }
            },
            onSettings: {
                ShellHaptics.selection()
                navigation.isPresentingSettings = true
            },
            filtersAreOn: model.serviceMode != .both || settings.searchDirectOnly,
            onFilter: {
                ShellHaptics.selection()
                isFiltering = true
            },
            dateCapsule: { tripTimeButton },
            routeChip: {
                if let route = model.selectedRoute {
                    routeChainChip(route)
                }
            }
        )
    }

    private var tripTimeButton: some View {
        Button {
            guard entitlementManager.hasAccess(to: .datePicker) else {
                return entitlementManager.presentPaywall(source: .datePicker, bypassSessionLimit: true)
            }
            searchFocused = false
            ShellHaptics.selection()
            isChoosingTime = true
        } label: {
            ShellTripTimeLabel(time: model.tripTime, timeFormat: settings.timeFormat)
                .frame(minHeight: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Chooses when to leave or arrive")
    }

    private var placesList: some View {
        ShellPlacesSearchList(
            model: model,
            places: places,
            recentTrips: recentSearches,
            canUseCurrentLocation: model.fromTitle != String(localized: "Current location")
                && location.authorizationStatus != .denied && location.authorizationStatus != .restricted,
            gate: gateTripPlanner,
            onCurrentLocation: {
                if let here = currentPlace {
                    Task { await model.choose(here, isFrom: model.step != .corridorTo) }
                } else {
                    model.wantsCurrentLocation = model.step != .corridorTo
                    location.requestLocationIfNeeded()
                }
            },
            onPick: pick,
            onSuggestion: pick,
            onDirections: directions,
            onNearby: { place in Task { await model.show(place) } }
        )
    }

    private var placePage: some View {
        Group {
            if let place = model.shownPlace {
                ShellPlaceStopsList(
                    place: place,
                    stops: model.placeStops,
                    isLoading: model.isLoadingPlaceStops,
                    onDirections: { directions(to: place) },
                    onStop: { model.beginCorridor(from: model.resolveStation($0.entry)) },
                    routes: model.servingRouteCodes,
                    load: { await model.loadServingRoutes(for: $0) }
                )
            }
        }
    }

    /// Picking while From or To is open fills it; from the first screen it plans a trip there.
    private func pick(_ place: SearchPlace) {
        searchFocused = false
        settings.recordRecentPlace(place)
        switch model.step {
        case .corridorFrom: Task { await model.choose(place, isFrom: true) }
        case .corridorTo: Task { await model.choose(place, isFrom: false) }
        default: directions(to: place)
        }
    }

    private func directions(to place: SearchPlace) {
        searchFocused = false
        Task {
            await model.directions(to: place, from: currentPlace)
            awaitLocationIfNeeded()
        }
    }

    /// From is still empty: fill it as soon as the phone knows where it is.
    private func awaitLocationIfNeeded() {
        guard model.corridorFrom == nil, currentPlace == nil else { return }
        model.wantsCurrentLocation = true
        location.requestLocationIfNeeded()
    }

    private func pick(_ suggestion: PlaceSuggestion, _ action: ShellPlaceAction) {
        Task {
            guard let place = await places.resolve(suggestion) else {
                navigation.offlineNotice = String(localized: "Couldn't load places. Check your connection and try again.")
                return
            }
            AppAnalytics.logEvent(.searchPlaceChosen)
            switch action {
            case .pick: pick(place)
            case .directions: directions(to: place)
            case .nearby:
                searchFocused = false
                await model.show(place)
            case .favorite:
                ShellHaptics.selection()
                if !settings.isFavoritePlace(place) { settings.toggleFavoritePlace(place) }
            }
        }
    }

    private func submitPlaces() {
        guard gateTripPlanner() else { return }
        switch model.step {
        case .entry:
            let q = SearchText.normalized(model.query)
            if let route = model.routeResults.first(where: { $0.code.lowercased() == q }) {
                model.selectRoute(route)
            } else if let stop = model.stopResults.first {
                pick(model.place(for: stop))
            } else if let place = places.suggestions.first {
                pick(place, .pick)
            }
        case .routeBoarding: model.submitRouteBoarding()
        case .routeDestination: model.submitRouteDestination()
        default:
            if !model.innerStopQuery.isEmpty, let stop = model.innerStopResults.first {
                pick(model.place(for: stop))
            } else if let place = places.suggestions.first {
                pick(place, .pick)
            }
        }
    }

    /// Apple Maps results under GO's own, in the current design.
    @ViewBuilder
    private var placeSuggestionRows: some View {
        if !places.suggestions.isEmpty {
            Section {
                ForEach(places.suggestions) { suggestion in
                    Button {
                        guard gateTripPlanner() else { return }
                        pick(suggestion, model.step == .entry ? .nearby : .pick)
                    } label: {
                        HStack(spacing: 12) {
                            ShellPlaceIcon(symbol: "mappin.circle.fill", height: 22)
                                .foregroundStyle(ShellTheme.primaryText)
                                .frame(width: 24)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 2) {
                                HighlightedText(text: suggestion.title, query: activeSearchQuery)
                                    .lineLimit(1)
                                if !suggestion.subtitle.isEmpty {
                                    Text(verbatim: suggestion.subtitle)
                                        .font(.system(size: 12))
                                        .foregroundStyle(ShellTheme.tertiaryText)
                                        .lineLimit(1)
                                }
                            }
                            Spacer(minLength: 8)
                        }
                        .contentShape(Rectangle())
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
            } header: { sectionHeader("Places") }
        } else if places.failed {
            emptyRow("Couldn't load places. Check your connection and try again.")
        }
    }

    /// Where to get on and off when an end of the trip is a place.
    @ViewBuilder
    private var placeWalkRows: some View {
        if let from = model.fromEndpoint { accessRow(from, isFrom: true, isFirst: true) }
        if let to = model.toEndpoint { accessRow(to, isFrom: false, isFirst: model.fromEndpoint == nil) }
    }

    private func accessRow(_ endpoint: SearchPlaceEndpoint, isFrom: Bool, isFirst: Bool) -> some View {
        let walks = endpoint.access.mode == .walk
        return HStack(spacing: 12) {
            HStack(spacing: 12) {
                Image(systemName: walks ? "figure.walk" : "car.fill")
                    .font(.body)
                    .foregroundStyle(ShellPlacesStyle.ink)
                    .frame(width: 24)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Group {
                        switch (isFrom, walks) {
                        case (true, true): Text("Walk to \(endpoint.stopName)")
                        case (true, false): Text("Drive to \(endpoint.stopName)")
                        case (false, true): Text("Walk from \(endpoint.stopName)")
                        case (false, false): Text("Drive from \(endpoint.stopName)")
                        }
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ShellTheme.primaryText)
                    Text(verbatim: accessText(endpoint.access, endpoint.distance))
                        .font(.caption)
                        .foregroundStyle(ShellTheme.secondaryText)
                }
                .multilineTextAlignment(.leading)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 8)
            if let stop = endpoint.stopLocation {
                let place = RideEnd(
                    name: endpoint.place.address.isEmpty ? endpoint.place.name : "\(endpoint.place.name), \(endpoint.place.address)",
                    latitude: endpoint.place.latitude, longitude: endpoint.place.longitude,
                    isCurrentLocation: isFrom ? model.fromIsCurrentLocation : model.toIsCurrentLocation
                )
                let station = RideEnd(name: endpoint.stopName, latitude: stop.latitude, longitude: stop.longitude)
                ShellAccessMenu(
                    from: isFrom ? place : station, to: isFrom ? station : place, walks: walks,
                    stops: otherStops(endpoint, isFrom: isFrom),
                    onShowOnMap: { showAccessOnMap(isFrom) },
                    onUseStop: { id in
                        if let stop = endpoint.options.first(where: { $0.id == id }) { model.useStop(stop, isFrom: isFrom) }
                    }
                )
                .equatable()
            }
        }
        .padding(.leading, ShellTheme.horizontalPadding)
        .padding(.trailing, 8)
        .padding(.vertical, 6)
        .padding(.top, isFirst && usesPlacesDesign && showsPlacesHeader ? ShellPlacesStyle.resultUnderlap : 0)
        .shellScheduleListRowChrome()
        .listRowSeparator(.hidden)
    }

    /// Best whole trip first; empty until worked out.
    private func otherStops(_ endpoint: SearchPlaceEndpoint, isFrom: Bool) -> [ShellAccessMenu.Stop] {
        (rankedStops[isFrom] ?? []).filter { $0.stop.id != endpoint.stop.id }.prefix(4).map { item in
            let access = item.access.mode == .walk
                ? String(localized: "\(item.access.minutes) min walk", comment: "Part of a trip summary.")
                : String(localized: "\(item.access.minutes) min drive", comment: "Part of a trip summary.")
            let ride = String(localized: "\(item.rideMinutes) min on GO", comment: "Part of a trip summary: time on GO trains and buses. Do not translate GO.")
            let changes = item.transfers == 0 ? String(localized: "Direct")
                : item.transfers == 1 ? String(localized: "1 transfer") : String(localized: "\(item.transfers) transfers")
            return .init(id: item.stop.id, name: item.stop.entry.name, detail: [access, ride, changes].joined(separator: " · "))
        }
    }

    /// Lowers the panel, then zooms the map to the walk or drive once it has settled.
    private func showAccessOnMap(_ isFrom: Bool) {
        guard let path = accessPaths[isFrom], path.count >= 2 else { return }
        navigation.prefersMediumHomeSheet = true
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(450))
            mapController.fit(path)
        }
    }

    private func accessText(_ access: PlaceAccess, _ distance: Double) -> String {
        let far = Measurement(value: distance, unit: UnitLength.meters).formatted(.measurement(width: .abbreviated, usage: .road))
        return access.mode == .walk
            ? String(localized: "About \(access.minutes) min walk", comment: "Estimated walking time to a bus stop, in minutes.")
            : String(localized: "About \(access.minutes) min by car · \(far)", comment: "Estimated drive to a stop and how far it is.")
    }

    // MARK: Unified search (entry / routeSearch)

    private var unifiedSearch: some View {
        VStack(spacing: 0) {
            List {
                if model.isCatalogLoading && model.routeResults.isEmpty {
                    ForEach(0..<5, id: \.self) { _ in
                        loadingRow("Loading routes…")
                    }
                } else {
                    if model.step == .entry, model.query.isEmpty, !recentSearches.isEmpty {
                        Section {
                            ForEach(recentSearches) { recent in
                                Button {
                                    guard gateTripPlanner() else { return }
                                    model.startFromRecent(recent)
                                } label: {
                                    HStack(spacing: 12) {
                                        if let routeCode = recent.routeCode, !routeCode.isEmpty {
                                            if recent.routeKind == "bus" {
                                                ShellBusRouteBadge(number: routeCode, numberSize: 13)
                                            } else {
                                                GOLineBadge(lineCode: routeCode, logoHeight: 12, fontSize: 13)
                                            }
                                        } else {
                                            Image(systemName: "clock.arrow.circlepath")
                                                .font(.system(size: 15, weight: .semibold))
                                                .foregroundStyle(ShellTheme.accent)
                                                .frame(width: 24)
                                        }

                                        VStack(alignment: .leading, spacing: 3) {
                                            Text("\(recent.fromName) \u{2192} \(recent.toName)")
                                                .font(.system(size: 15, weight: .semibold))
                                                .foregroundStyle(ShellTheme.primaryText)
                                                .lineLimit(1)

                                            if let dir = recent.directionName, !dir.isEmpty {
                                                Text(dir)
                                                    .font(.system(size: 12, weight: .regular))
                                                    .foregroundStyle(ShellTheme.secondaryText)
                                                    .lineLimit(1)
                                            }
                                        }

                                        Spacer(minLength: 8)

                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 11, weight: .semibold))
                                            .foregroundStyle(ShellTheme.secondaryText.opacity(0.5))
                                    }
                                    .contentShape(Rectangle())
                                    .padding(.vertical, 4)
                                }
                                .buttonStyle(.plain)
                                .listRowBackground(Color.clear)
                                .listRowSeparator(.hidden)
                                .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                    Button(role: .destructive) {
                                        withAnimation(.easeOut(duration: 0.2)) {
                                            settings.removeShellRecentSearch(recent)
                                        }
                                    } label: {
                                        Label("Delete", systemImage: "trash")
                                    }
                                }
                                .postHogMask()
                            }
                            .onDelete { indexSet in
                                withAnimation(.easeOut(duration: 0.2)) {
                                    let visible = recentSearches
                                    for index in indexSet where visible.indices.contains(index) {
                                        settings.removeShellRecentSearch(visible[index])
                                    }
                                }
                            }
                        } header: {
                            HStack {
                                sectionHeader("Recently searched")
                                Spacer()
                                Button {
                                    withAnimation(.easeOut(duration: 0.2)) {
                                        settings.clearShellRecentSearches()
                                    }
                                } label: {
                                    Text("Clear History")
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(ShellTheme.accent)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                    if !model.routeResults.isEmpty {
                        Section {
                            ForEach(model.routeResults) { route in
                                routeRow(route)
                            }
                        } header: {
                            if model.step == .entry, !model.query.isEmpty, !model.stopResults.isEmpty {
                                sectionHeader("Routes & Lines")
                            }
                        }
                    }
                    if model.step == .entry, !model.query.isEmpty, !model.stopResults.isEmpty {
                        Section {
                            ForEach(model.stopResults) { stop in
                                stopRow(stop) {
                                    model.beginCorridor(from: model.resolveStation(stop))
                                }
                            }
                        } header: {
                            sectionHeader("Stops & Stations")
                        }
                    }
                    if model.step == .entry, !model.query.isEmpty { placeSuggestionRows }
                    if model.step == .entry, model.query.isEmpty {
                        moreSection
                    }
                    let hasResults = places.isSearching || places.failed || !places.suggestions.isEmpty || !model.routeResults.isEmpty || (model.step == .entry && !model.stopResults.isEmpty)
                    if !model.query.isEmpty, !hasResults {
                        emptyRow("No matches for \u{201C}\(model.query)\u{201D}")
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.immediately)
        }
    }

    private var moreSection: some View {
        Section {
            moreRow("Find by route number", symbol: "number") {
                guard gateTripPlanner() else { return }
                model.beginRouteSearch()
            }
            moreRow("Find by stops (From \u{2192} To)", symbol: "arrow.left.and.right") {
                guard gateTripPlanner() else { return }
                model.beginCorridor()
            }
            moreRow("Find by stop", symbol: "mappin.and.ellipse") {
                guard gateTripPlanner() else { return }
                model.beginStopPick()
            }
        } header: { sectionHeader("More") }
    }

    // MARK: Direction list

    private var directionList: some View {
        let directions: [ShellRouteDirection] = {
            if let custom = model.selectedRoute?.directions, !custom.isEmpty {
                return custom
            }
            if let code = model.selectedRoute?.code {
                return [
                    ShellRouteDirection(lineCode: code, direction: "E", display: ""),
                    ShellRouteDirection(lineCode: code, direction: "W", display: "")
                ]
            }
            return []
        }()

        return List {
            Section {
                ForEach(directions, id: \.self) { direction in
                    Button { model.selectDirection(direction) } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "arrow.triangle.branch")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(ShellTheme.accent)
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(direction.directionName)
                                    .font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(ShellTheme.primaryText)
                                if direction.directionName != direction.cardinalDirection && !direction.cardinalDirection.isEmpty {
                                    Text(direction.cardinalDirection)
                                        .font(.system(size: 12))
                                        .foregroundStyle(ShellTheme.tertiaryText)
                                        .lineLimit(1)
                                }
                            }
                            Spacer(minLength: 8)
                        }
                        .contentShape(Rectangle())
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.plain)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                }
            } header: { sectionHeader("Direction") }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    private func displayIfMeaningful(_ display: String) -> String? {
        let trimmed = display.trimmingCharacters(in: .whitespaces)
        return trimmed.isEmpty ? nil : trimmed
    }

    // MARK: Route stop list (boarding / destination)

    private var routeStopList: some View {
        VStack(spacing: 0) {
            if model.isLoadingStops {
                loadingState("Loading stops…")
            } else if model.stopsError {
                errorState("Couldn't load stops for this route.", retry: model.retryRouteStops)
            } else {
                let stops = model.step == .routeBoarding ? model.boardingCandidates : model.destinationCandidates
                if stops.isEmpty {
                    emptyState(model.step == .routeDestination
                               ? "No stops after your boarding point."
                               : "No stops match your search.")
                } else {
                    List {
                        ForEach(stops) { stop in
                            Button {
                                if model.step == .routeBoarding {
                                    model.selectBoarding(stop)
                                } else {
                                    model.selectRouteDestination(stop)
                                }
                            } label: {
                                routeStopRowLabel(stop)
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                    .scrollDismissesKeyboard(.immediately)
                }
            }
        }
    }

    private func routeStopRowLabel(_ stop: RouteStop) -> some View {
        HStack(spacing: 12) {
            Image(systemName: stop.isMajor ? "smallcircle.filled.circle" : "circle")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(ShellTheme.accent)
                .frame(width: 24)
            HighlightedText(text: stop.name, query: model.routeStopQuery)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
        }
        .contentShape(Rectangle())
        .padding(.vertical, 4)
    }

    // MARK: Inner stop list (corridor + single stop)

    private var innerStopList: some View {
        VStack(spacing: 0) {
            if model.innerStopResults.isEmpty, places.suggestions.isEmpty, !places.failed || model.step == .stopPick {
                emptyState(innerStopEmptyMessage)
            } else {
                List {
                    ForEach(model.innerStopResults) { entry in
                        stopRow(entry) {
                            let station = model.resolveStation(entry)
                            switch model.step {
                            case .corridorFrom: model.selectCorridorFrom(station)
                            case .corridorTo:   model.selectCorridorTo(station)
                            case .stopPick:     model.selectStop(station)
                            default: break
                            }
                        }
                    }
                    if model.step != .stopPick, !model.innerStopQuery.isEmpty { placeSuggestionRows }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .scrollDismissesKeyboard(.immediately)
            }
        }
    }

    /// Explains *why* the To list came back empty when it's the reachability
    /// guardrail at work, rather than looking like a broken search (e.g.
    /// Brampton → Milton: no direct connection, so nothing to suggest).
    private var innerStopEmptyMessage: String {
        guard !model.innerStopQuery.isEmpty else { return String(localized: "Start typing to search stops") }
        if model.step == .corridorTo, let from = model.corridorFrom,
           let reachable = model.corridorReachableCodes, reachable.isEmpty {
            return String(localized: "No stops connect directly from \(from.displayName).")
        }
        return String(localized: "No stops match your search.")
    }

    // MARK: Destination list (single-stop path)

    private var destinationList: some View {
        Group {
            if model.isLoadingDestinations {
                loadingState("Finding destinations…")
            } else if model.destinationsError {
                errorState("Couldn't load destinations from this stop.", retry: model.retryDestinations)
            } else if model.destinations.isEmpty {
                emptyState("No scheduled destinations from this stop today.")
            } else {
                List {
                    Section {
                        ForEach(model.destinations) { line in
                            Button { model.selectDestination(line) } label: {
                                HStack(spacing: 12) {
                                    GOLineBadge(lineCode: line.lineCode)
                                        .frame(width: 34)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(RouteStopsProvider.name(forStopCode: line.destinationStop))
                                            .font(.system(size: 16, weight: .medium))
                                            .foregroundStyle(ShellTheme.primaryText)
                                            .lineLimit(1)
                                        if let display = displayIfMeaningful(line.display ?? "") {
                                            Text(display)
                                                .font(.system(size: 12))
                                                .foregroundStyle(ShellTheme.tertiaryText)
                                                .lineLimit(1)
                                        }
                                    }
                                    Spacer(minLength: 8)
                                }
                                .contentShape(Rectangle())
                                .padding(.vertical, 4)
                            }
                            .buttonStyle(.plain)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                        }
                    } header: { sectionHeader("Reachable destinations") }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
            }
        }
    }

    // MARK: Result (Trips schedule view)

    private var resultView: some View {
        List {
            if let result = model.result {
                let from = model.resolveStation(forCode: result.fromCode)
                let to = model.resolveStation(forCode: result.toCode)

                placeWalkRows
                if !usesPlacesDesign { directOnlyToggle }

                if displayedTrips.isEmpty && (model.isChoosingStops || !hasRequestedResults || routeViewModel.isLoading || routeViewModel.isSearchingTrips
                    || routeViewModel.fromStation.stopCode != from.stopCode
                    || routeViewModel.toStation.stopCode != to.stopCode), !knowsNothingAtChosenTime(from: from, to: to) {
                    ForEach(0..<4, id: \.self) { _ in
                        ShellScheduleSkeletonRow()
                            .shellScheduleListRowChrome()
                            .listRowSeparator(.hidden)
                    }
                } else if let notice = routeViewModel.serviceDateNotice, displayedTrips.isEmpty {
                    nextServiceNotice(notice)
                        .shellScheduleListRowChrome()
                        .listRowSeparator(.hidden)
                } else if timeHidesAllTrips {
                    noTripsAtChosenTime
                        .shellScheduleListRowChrome()
                        .listRowSeparator(.hidden)
                } else if directOnlyHidesAllTrips {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("No direct trips on this route.")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(ShellTheme.primaryText)
                        Text("Turn off Direct trips only to see trips with a transfer.")
                            .font(.system(size: 13))
                            .foregroundStyle(ShellTheme.secondaryText)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, ShellTheme.horizontalPadding)
                    .padding(.vertical, 12)
                    .shellScheduleListRowChrome()
                    .listRowSeparator(.hidden)
                } else if displayedTrips.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(routeViewModel.error == nil
                            ? (model.serviceMode == .trains
                                ? String(localized: "No upcoming trains on this corridor.", comment: "Empty state title when no trains are scheduled on the selected corridor")
                                : String(localized: "No upcoming trips on this route.", comment: "Empty state title when no trips are scheduled on the selected route"))
                            : String(localized: "Schedule unavailable", comment: "Error title when the schedule could not be loaded"))
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(ShellTheme.primaryText)
                        Text(routeViewModel.error ?? (model.serviceMode == .both
                            ? String(localized: "Try another destination or choose a different date.", comment: "Empty state subtitle suggesting another destination or date")
                            : String(localized: "Try All to include other service types, or choose a different date.", comment: "Empty state subtitle suggesting switching filter to All or choosing another date")))
                            .font(.system(size: 13))
                            .foregroundStyle(ShellTheme.secondaryText)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, ShellTheme.horizontalPadding)
                    .padding(.vertical, 12)
                    .shellScheduleListRowChrome()
                    .listRowSeparator(.hidden)
                } else {
                    let rows = visibleTrips
                    let nextFreeID = ProFeatureGate.freeNextTripID(in: rows, now: now)
                    ForEach(Array(rows.enumerated()), id: \.element.id) { index, trip in
                        if showsDateHeader(for: trip) {
                            Text(trip.departDate.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()))
                                .font(.system(size: 13, weight: .semibold))
                                .foregroundStyle(ShellTheme.secondaryText)
                                .padding(.horizontal, ShellTheme.horizontalPadding)
                                .padding(.vertical, 12)
                                .shellScheduleListRowChrome()
                                .listRowSeparator(.hidden)
                        }
                        Group {
                            if usesPlacesDesign, tripRowStyle != .current {
                                ShellSearchTripRow(
                                    trip: trip, from: from, to: to, now: now,
                                    unlocksPlatform: trip.id == nextFreeID,
                                    style: tripRowStyle,
                                    showsTopDivider: index > 0,
                                    onTap: { handleTripRowTap(trip, from: from, to: to) }
                                )
                            } else {
                                ShellTripScheduleRow(
                                    trip: trip,
                                    from: from,
                                    to: to,
                                    fareDual: routeViewModel.routeFareDual,
                                    now: now,
                                    unlocksPlatform: trip.id == nextFreeID,
                                    limitsTerminusToDirectTrips: true,
                                    showsAccessibilityBadge: false,
                                    onTap: { handleTripRowTap(trip, from: from, to: to) }
                                )
                            }
                        }
                        .accessibilityIdentifier("uitest.searchTripRow")
                        .onAppear { handleResultRowAppear(for: trip) }
                        .shellSwipeAddToMyTrains(trip: trip, from: from, to: to, isSaved: tracker.isSaved(trip: trip, from: from, to: to)) {
                            addTrain(trip, from: from, to: to)
                        }
                        .shellScheduleListRowChrome()
                        .overlay(alignment: .topLeading) {
                            if index > 0, usesPlacesDesign, tripRowStyle.showsRouteTile {
                                Rectangle()
                                    .fill(ShellTheme.cardBorder)
                                    .frame(height: 1 / 3)
                                    .padding(.leading, ShellTheme.horizontalPadding)
                                    .padding(.trailing, ShellSearchTripRow.tileWidth)
                                    .allowsHitTesting(false)
                            }
                        }
                        // Draw the route-tile divider inside the row so the colored tiles meet.
                        .listRowSeparator(usesPlacesDesign && tripRowStyle.showsRouteTile
                            ? .hidden : (index == 0 ? .hidden : .automatic))

                        if let adSlot = ads.departureAdSlot(afterRowAt: index, rowCount: rows.count) {
                            ShellDepartureAdRow(slot: adSlot)
                        }
                    }

                    if routeViewModel.isLoading || routeViewModel.isLoadingMore {
                        ShellSearchFindingMoreRow()
                            .shellScheduleListRowChrome()
                            .listRowSeparator(.hidden)
                    } else if displayedTrips.count <= 2, !routeViewModel.failedSources.isEmpty {
                        ShellSearchFewerTripsNote {
                            Task { await routeViewModel.reloadTrips(forceScheduleRefresh: true) }
                        }
                        .shellScheduleListRowChrome()
                        .listRowSeparator(.hidden)
                    }
                }
            }
        }
        .id(model.serviceMode)
        .listStyle(.plain)
        .listRowSpacing(0)
        #if DEBUG
        .overlay(alignment: .bottom) {
            if usesPlacesDesign, !displayedTrips.isEmpty {
                SearchTripRowSwitcher(style: Binding(get: { tripRowStyle }, set: { storedTripRowStyle = $0.rawValue }))
                    .padding(.bottom, 14)
            }
        }
        #endif
        .scrollContentBackground(.hidden)
        // Scroll room to clear the tab bar. A bottom safe-area inset would take fixed
        // height instead, and at the medium detent push the pinned header off the top.
        .contentMargins(.bottom, ShellTheme.chromeInset, for: .scrollContent)
        .refreshable {
            ShellHaptics.lightImpact()
            now = Date()
            await routeViewModel.reloadTrips(forceScheduleRefresh: true)
            ShellHaptics.refreshCompleted()
        }
    }

    /// Hides itineraries with a change, for riders who want a single train or bus.
    private var directOnlyToggle: some View {
        Toggle(isOn: Binding(
            get: { settings.searchDirectOnly },
            set: { enabled in
                ShellHaptics.selection()
                withAnimation(ShellAddRouteModel.chainAnimation) { settings.searchDirectOnly = enabled }
                AppAnalytics.logEvent(.searchDirectOnlyToggled(enabled: enabled))
            }
        )) {
            Label("Direct trips only", systemImage: "arrow.right")
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(ShellTheme.primaryText)
        }
        .tint(ShellTheme.onTime)
        .padding(.horizontal, ShellTheme.horizontalPadding)
        .padding(.vertical, 4)
        .shellScheduleListRowChrome()
        .listRowSeparator(.hidden)
        .accessibilityHint("Hides trips that need a transfer")
    }

    /// Another day's timetable is complete as soon as it has trips, so there is no need
    /// to wait for fares and platforms before saying none match the time.
    private func knowsNothingAtChosenTime(from: GOStation, to: GOStation) -> Bool {
        !viewingToday && timeHidesAllTrips
            && routeViewModel.fromStation.stopCode == from.stopCode && routeViewModel.toStation.stopCode == to.stopCode
            && Calendar.current.isDate(routeViewModel.selectedServiceDate, inSameDayAs: model.selectedDate)
    }

    private var noTripsAtChosenTime: some View {
        let day = trips(directOnly: settings.searchDirectOnly, at: .now)
        return VStack(spacing: 20) {
            VStack(spacing: 6) {
                Text("No trips at that time.")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(ShellTheme.primaryText)
                Group {
                    switch model.tripTime {
                    case .departAt:
                        if let last = day.map(\.departDate).max() {
                            Text("The last trip that day leaves at \(last.formattedTransitTime(using: settings.timeFormat)).")
                        }
                    case .arriveBy:
                        if let first = day.map(\.arrivalDate).min() {
                            Text("The first trip that day arrives at \(first.formattedTransitTime(using: settings.timeFormat)).")
                        }
                    case .now: EmptyView()
                    }
                }
                .font(.system(size: 15))
                .foregroundStyle(ShellTheme.secondaryText)
            }
            .multilineTextAlignment(.center)
            if case .departAt(let date) = model.tripTime,
               let next = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: date)) {
                Button {
                    ShellHaptics.selection()
                    model.setTripTime(.departAt(next))
                } label: {
                    Text("Show \(nextServiceDayLabel(next)) \("trips")")
                        .font(.system(size: 15, weight: .semibold))
                        .padding(.horizontal, 22)
                        .padding(.vertical, 13)
                        .modifier(ShellRoutesNextServiceDayButtonChrome())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 180)
        .padding(.horizontal, ShellTheme.horizontalPadding)
        .padding(.vertical, 24)
    }

    private func nextServiceNotice(_ notice: String) -> some View {
        VStack(spacing: 20) {
            Text(notice)
                .font(.system(size: 15))
                .foregroundStyle(ShellTheme.secondaryText)
                .multilineTextAlignment(.center)
                .lineSpacing(4)
                .fixedSize(horizontal: false, vertical: true)
            if let nextTrip = routeViewModel.nextAvailableTrip {
                Button {
                    // Keep Search's date header and filtering aligned with the VM.
                    routeViewModel.showNextServiceDay()
                    model.selectedDate = routeViewModel.selectedServiceDate
                    if usesPlacesDesign { model.setTripTime(.departAt(nextTrip.departDate)) }
                    displayedTripCount = Self.initialPageSize
                } label: {
                    Text("Show \(nextServiceDayLabel(nextTrip.departDate)) \(nextTrip.mode == .train && !nextTrip.isMixedMode ? "trains" : "trips")")
                        .font(.system(size: 15, weight: .semibold))
                        .padding(.horizontal, 22)
                        .padding(.vertical, 13)
                        .modifier(ShellRoutesNextServiceDayButtonChrome())
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 180)
        .padding(.horizontal, ShellTheme.horizontalPadding)
        .padding(.vertical, 24)
    }

    private func nextServiceDayLabel(_ date: Date) -> String {
        if Calendar.current.isDateInTomorrow(date) {
            return String(localized: "tomorrow's", comment: "Possessive word for tomorrow in 'See tomorrow's departures'")
        }
        return date.formatted(.dateTime.weekday(.wide).locale(.autoupdatingCurrent))
    }

    private func showsDateHeader(for trip: GoViewModel.GoTrip) -> Bool {
        guard viewingToday, !Calendar.current.isDateInToday(trip.departDate) else { return false }
        guard let index = visibleTrips.firstIndex(where: { $0.id == trip.id }), index > 0 else { return true }
        return !Calendar.current.isDate(visibleTrips[index - 1].departDate, inSameDayAs: trip.departDate)
    }

    private var viewingToday: Bool {
        Calendar.current.isDateInToday(model.selectedDate)
    }

    private var displayedTrips: [GoViewModel.GoTrip] {
        trips(directOnly: settings.searchDirectOnly)
    }

    /// Direct only hid every trip on the selected day (there are trips with a change).
    private var directOnlyHidesAllTrips: Bool {
        settings.searchDirectOnly && displayedTrips.isEmpty && !trips(directOnly: false).isEmpty
    }

    /// There are trips that day, just not at the chosen time.
    private var timeHidesAllTrips: Bool {
        model.tripTime != .now && displayedTrips.isEmpty && !trips(directOnly: settings.searchDirectOnly, at: .now).isEmpty
    }

    private func trips(directOnly: Bool, at chosen: SearchTripTime? = nil) -> [GoViewModel.GoTrip] {
        let time = chosen ?? model.tripTime
        let trips = model.filteredTrips(routeViewModel.trips, directOnly: directOnly).filter { trip in
            // Leave time to get to the stop, and from the last one.
            guard time.allows(depart: trip.departDate.addingTimeInterval(-accessSeconds(model.fromEndpoint)),
                              arrive: trip.arrivalDate.addingTimeInterval(accessSeconds(model.toEndpoint))) else { return false }
            if viewingToday {
                guard GoTripList.isActiveTrip(trip, now: now) else { return false }
                return trip.departDate > now.addingTimeInterval(accessSeconds(model.fromEndpoint)) && Calendar.current.isDateInToday(trip.departDate)
            }
            return Calendar.current.isDate(trip.departDate, inSameDayAs: model.selectedDate)
        }
        return trips.sorted(by: time.precedes)
    }

    private var visibleTrips: [GoViewModel.GoTrip] {
        Array(displayedTrips.prefix(displayedTripCount))
    }

    private func handleResultRowAppear(for trip: GoViewModel.GoTrip) {
        guard let index = visibleTrips.firstIndex(where: { $0.id == trip.id }) else { return }
        let thresholdIndex = max(0, visibleTrips.count - 2)
        guard index >= thresholdIndex else { return }

        if displayedTripCount < displayedTrips.count {
            let nextCount = min(displayedTrips.count, displayedTripCount + Self.pageStepSize)
            withAnimation(.easeOut(duration: 0.2)) {
                displayedTripCount = nextCount
            }
        } else if routeViewModel.hasMoreScheduledTrips {
            routeViewModel.loadMoreTripsIfNeeded()
        }
    }

    private func handleTripRowTap(_ trip: GoViewModel.GoTrip, from: GOStation, to: GOStation) {
        AppAnalytics.logEvent(.searchResultTapped)
        ShellScheduleRowActions.handleRowTap(
            trip: trip,
            from: from,
            to: to,
            navigation: navigation,
            entitlementManager: entitlementManager,
            settings: settings,
            source: .addRoute
        )
    }

    private func addTrain(_ trip: GoViewModel.GoTrip, from: GOStation, to: GOStation) {
        ShellScheduleRowActions.addFromSwipe(
            trip: trip,
            from: from,
            to: to,
            navigation: navigation,
            entitlementManager: entitlementManager,
            settings: settings
        )
    }

    // MARK: Shared rows / states

    private func routeRow(_ route: ShellRouteEntry) -> some View {
        Button {
            guard gateTripPlanner() else { return }
            model.selectRoute(route)
        } label: {
            HStack(spacing: 12) {
                routeLeadingBadge(route)
                    .frame(minWidth: 42, alignment: .leading)
                VStack(alignment: .leading, spacing: 2) {
                    HighlightedText(text: routeRowTitle(route), query: model.query)
                        .lineLimit(1)
                    Text(route.subtitle)
                        .font(.system(size: 12))
                        .foregroundStyle(ShellTheme.tertiaryText)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(ShellTheme.tertiaryText)
            }
            .contentShape(Rectangle())
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    /// Trains use the coloured GO line logo (`GOLineBadge`); buses use the flat
    /// corridor-colour capsule (`ShellBusRouteBadge`).
    @ViewBuilder
    private func routeLeadingBadge(_ route: ShellRouteEntry) -> some View {
        switch route.kind {
        case .train:
            GOLineBadge(lineCode: route.code)
        case .bus:
            ShellBusRouteBadge(number: route.code, numberSize: 15)
        }
    }

    /// Bus number now lives in the badge, so the title drops the "code · " prefix.
    private func routeRowTitle(_ route: ShellRouteEntry) -> String {
        switch route.kind {
        case .train:
            return route.name
        case .bus:
            return route.name.isEmpty ? "Route \(route.code)" : route.name
        }
    }

    private func stopRow(_ entry: GOStopEntry, action: @escaping () -> Void) -> some View {
        Button {
            guard gateTripPlanner() else { return }
            action()
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    HighlightedText(text: entry.name, query: activeSearchQuery)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Text(entry.kind.label)
                        .font(.system(size: 12))
                        .foregroundStyle(ShellTheme.tertiaryText)
                    let routes = model.servingRouteCodes(for: entry)
                    if !routes.isEmpty {
                        WrappingChipLayout {
                            ForEach(routes, id: \.self) { code in
                                servingRouteChip(code)
                                    .fixedSize()
                            }
                        }
                        .padding(.top, 4)
                    }
                }
                Spacer(minLength: 8)
            }
            .contentShape(Rectangle())
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .task(id: entry.code) { await model.loadServingRoutes(for: entry) }
    }

    @ViewBuilder
    private func servingRouteChip(_ code: String) -> some View {
        if GOLine.find(code: code) != nil || code == UPExpressBrand.routeID {
            GOLineBadge(lineCode: code, logoHeight: 12, fontSize: 13)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(ShellTheme.fieldBackground, in: Capsule())
        } else {
            ShellBusRouteBadge(number: code, numberSize: 13)
        }
    }

    private func moreRow(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(ShellTheme.primaryText)
                    .frame(width: 24)
                Text(LocalizedStringKey(title))
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(ShellTheme.primaryText)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(ShellTheme.tertiaryText)
            }
            .contentShape(Rectangle())
            .padding(.vertical, 4)
        }
        .buttonStyle(.plain)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private func sectionHeader(_ text: String) -> some View {
        Text(LocalizedStringKey(text))
            .font(.system(size: 12, weight: .semibold))
            .tracking(ShellTheme.sectionLabelTracking)
            .foregroundStyle(ShellTheme.tertiaryText)
            .textCase(nil)
    }

    private func loadingRow(_ text: String) -> some View {
        ShellSearchListSkeletonRow()
            .accessibilityLabel(LocalizedStringKey(text))
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private func emptyRow(_ text: String) -> some View {
        Text(LocalizedStringKey(text))
            .font(.system(size: 14))
            .foregroundStyle(ShellTheme.secondaryText)
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }

    private func loadingState(_ text: String) -> some View {
        VStack(spacing: 0) {
            ForEach(0..<6, id: \.self) { _ in
                ShellSearchListSkeletonRow()
                    .padding(.horizontal, ShellTheme.horizontalPadding)
                    .padding(.vertical, 8)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(LocalizedStringKey(text))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func emptyState(_ text: String) -> some View {
        VStack(spacing: 6) {
            Image(systemName: "mappin.slash")
                .font(.system(size: 26))
                .foregroundStyle(ShellTheme.tertiaryText)
            Text(LocalizedStringKey(text))
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(ShellTheme.primaryText)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func errorState(_ text: String, retry: @escaping () -> Void) -> some View {
        VStack(spacing: 12) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 26))
                .foregroundStyle(ShellTheme.tertiaryText)
            Text(LocalizedStringKey(text))
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(ShellTheme.primaryText)
                .multilineTextAlignment(.center)
            Button("Try again", action: retry)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(ShellTheme.accent)
        }
        .padding(.horizontal, 32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Placeholder for API-backed route, stop, and destination search rows.
private struct ShellSearchListSkeletonRow: View {
    var body: some View {
        HStack(spacing: 12) {
            ShellSkeleton.block(width: 24, height: 24, cornerRadius: 12)
            VStack(alignment: .leading, spacing: 7) {
                ShellSkeleton.block(width: 164, height: 15)
                ShellSkeleton.block(width: 106, height: 11, cornerRadius: 4)
            }
            Spacer(minLength: 8)
        }
        .padding(.vertical, 6)
        .accessibilityElement(children: .ignore)
        .shimmering()
    }
}

// MARK: - Highlighted Search Text

struct HighlightedText: View {
    let text: String
    let query: String
    var highlightColor: Color = ShellTheme.accent
    var baseFont: Font = .system(size: 16, weight: .medium)
    var baseColor: Color = ShellTheme.primaryText

    var body: some View {
        composedText
    }

    private var composedText: Text {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else {
            return Text(text).font(baseFont).foregroundColor(baseColor)
        }

        var result: Text? = nil
        var searchRange = text.startIndex..<text.endIndex

        while let matchRange = text.range(of: q, options: .caseInsensitive, range: searchRange) {
            let before = String(text[searchRange.lowerBound..<matchRange.lowerBound])
            let match = String(text[matchRange])

            if !before.isEmpty {
                let chunk = Text(before).font(baseFont).foregroundColor(baseColor)
                result = (result == nil) ? chunk : (result! + chunk)
            }

            let matchChunk = Text(match).font(baseFont.weight(.bold)).foregroundColor(highlightColor)
            result = (result == nil) ? matchChunk : (result! + matchChunk)

            searchRange = matchRange.upperBound..<text.endIndex
        }

        let remaining = String(text[searchRange])
        if !remaining.isEmpty {
            let chunk = Text(remaining).font(baseFont).foregroundColor(baseColor)
            result = (result == nil) ? chunk : (result! + chunk)
        }

        return result ?? Text(text).font(baseFont).foregroundColor(baseColor)
    }
}

// MARK: - Route Menu Badge Renderer (cached in-memory icons for native menu)

@MainActor
enum RouteMenuBadgeRenderer {
    private static var cache: [String: UIImage] = [:]

    static func icon(for route: ShellRouteEntry) -> UIImage {
        if let cached = cache[route.id] { return cached }
        let img = render(route: route)
        cache[route.id] = img
        return img
    }

    /// Coloured GO line circle for a bare line code (Routes line filter menu).
    static func trainIcon(forLineCode code: String) -> UIImage {
        let key = "line.train.\(code.uppercased())"
        if let cached = cache[key] { return cached }
        let img = renderTrainIcon(code: code)
        cache[key] = img
        return img
    }

    private static func render(route: ShellRouteEntry) -> UIImage {
        if route.kind == .train {
            return renderTrainIcon(code: route.code)
        } else {
            return renderBusBadge(code: route.code)
        }
    }

    private static func renderTrainIcon(code: String) -> UIImage {
        let size = CGSize(width: 26, height: 26)
        let renderer = UIGraphicsImageRenderer(size: size)
        let img = renderer.image { _ in
            let rect = CGRect(origin: .zero, size: size)
            let path = UIBezierPath(ovalIn: rect)

            let line = GOLine.find(code: code)
            let colorHex = line?.color ?? "#00853E"
            let uiColor = UIColor(hex: colorHex)
            uiColor.setFill()
            path.fill()

            if let logo = UIImage(named: "GO_Transit_white") {
                // Strictly preserve the 2.09:1 aspect ratio so the rings remain perfectly circular
                let logoAspect = logo.size.width / max(logo.size.height, 1)
                let logoW: CGFloat = 17.0
                let logoH: CGFloat = logoW / logoAspect
                let logoRect = CGRect(
                    x: (size.width - logoW) / 2.0,
                    y: (size.height - logoH) / 2.0,
                    width: logoW,
                    height: logoH
                )
                logo.withTintColor(.white, renderingMode: .alwaysOriginal).draw(in: logoRect)
            } else {
                let text = code as NSString
                let font = UIFont.systemFont(ofSize: 10, weight: .bold)
                let attrs: [NSAttributedString.Key: Any] = [
                    .font: font,
                    .foregroundColor: UIColor.white
                ]
                let textSize = text.size(withAttributes: attrs)
                let textRect = CGRect(
                    x: (size.width - textSize.width) / 2.0,
                    y: (size.height - textSize.height) / 2.0,
                    width: textSize.width,
                    height: textSize.height
                )
                text.draw(in: textRect, withAttributes: attrs)
            }
        }
        return img.withRenderingMode(.alwaysOriginal)
    }

    private static func renderBusBadge(code: String) -> UIImage {
        let cleanCode = code.trimmingCharacters(in: .whitespaces)
        let text = cleanCode as NSString
        let font = UIFont.systemFont(ofSize: 11, weight: .bold)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: UIColor(BusRouteTint.searchInk(cleanCode))
        ]
        let textSize = text.size(withAttributes: attrs)
        let width = max(30, textSize.width + 12)
        let height: CGFloat = 20
        let size = CGSize(width: width, height: height)

        let renderer = UIGraphicsImageRenderer(size: size)
        let img = renderer.image { _ in
            let rect = CGRect(origin: .zero, size: size)
            let path = UIBezierPath(roundedRect: rect, cornerRadius: 6)

            let uiColor = UIColor(BusRouteTint.searchFill(cleanCode))
            uiColor.setFill()
            path.fill()

            let textRect = CGRect(
                x: (size.width - textSize.width) / 2,
                y: (size.height - textSize.height) / 2,
                width: textSize.width,
                height: textSize.height
            )
            text.draw(in: textRect, withAttributes: attrs)
        }
        return img.withRenderingMode(.alwaysOriginal)
    }
}

// MARK: - Route Chain Menu Chip (Isolated Equatable View)

private struct RouteChainMenuChip: View, Equatable {
    let route: ShellRouteEntry
    /// New Search design: GO logo in the route colour and a bigger number.
    var showsLogo = false
    let onSelect: (ShellRouteEntry) -> Void

    static func == (lhs: RouteChainMenuChip, rhs: RouteChainMenuChip) -> Bool {
        lhs.route.id == rhs.route.id && lhs.route.code == rhs.route.code && lhs.route.kind == rhs.route.kind && lhs.showsLogo == rhs.showsLogo
    }

    var body: some View {
        Menu {
            let trains = ShellRouteCatalog.shared.trainLines
            if !trains.isEmpty {
                Section("Train Lines") {
                    ForEach(trains) { train in
                        let isSelected = route.kind == .train && route.code.caseInsensitiveCompare(train.code) == .orderedSame
                        Button {
                            onSelect(train)
                        } label: {
                            Label {
                                if isSelected {
                                    Text("✓  \(train.menuTitle)")
                                        .bold()
                                } else {
                                    Text(train.menuTitle)
                                }
                            } icon: {
                                Image(uiImage: RouteMenuBadgeRenderer.icon(for: train))
                            }
                        }
                    }
                }
            }

            let buses = ShellRouteCatalog.shared.busRoutes
            if !buses.isEmpty {
                Section("Bus Routes") {
                    ForEach(buses) { bus in
                        let isSelected = route.kind == .bus && route.code.caseInsensitiveCompare(bus.code) == .orderedSame
                        Button {
                            onSelect(bus)
                        } label: {
                            Label {
                                if isSelected {
                                    Text("✓  \(bus.menuTitle)")
                                        .bold()
                                } else {
                                    Text(bus.menuTitle)
                                }
                            } icon: {
                                Image(uiImage: RouteMenuBadgeRenderer.icon(for: bus))
                            }
                        }
                    }
                }
            }
        } label: {
            HStack(spacing: 6) {
                if showsLogo, route.kind == .bus {
                    Image("GO_Transit_white")
                        .renderingMode(.template)
                        .resizable()
                        .scaledToFit()
                        .frame(height: 15)
                        .foregroundStyle(BusRouteTint.logo(route.code))
                        .accessibilityHidden(true)
                    Text(verbatim: route.code)
                        .font(.system(size: 20, weight: .heavy, design: .rounded))
                        .foregroundStyle(ShellTheme.primaryText)
                } else if showsLogo {
                    GOLineBadge(lineCode: route.code, logoHeight: 15, fontSize: 20)
                } else if route.kind == .bus {
                    Image(systemName: "bus.fill")
                        .font(.system(size: 12, weight: .semibold))
                        .frame(width: 26, height: 26)
                        .busRouteCircle(route.code)

                    Text(route.code)
                        .font(.system(size: 15, weight: .bold, design: .rounded))
                        .foregroundStyle(ShellTheme.primaryText)
                } else {
                    GOLineBadge(lineCode: route.code)
                }

                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(ShellTheme.secondaryText)
            }
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(ShellTheme.primaryText)
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(height: 50)
            .background(showsLogo ? ShellTheme.cardBackground : ShellTheme.fieldBackground, in: Capsule())
        }
        .id("route")
        .transition(.asymmetric(
            insertion: .move(edge: .trailing).combined(with: .opacity),
            removal: .opacity
        ))
    }
}

