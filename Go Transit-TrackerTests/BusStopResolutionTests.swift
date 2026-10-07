import XCTest
@testable import Go_Transit_Tracker

//
//  BusStopResolutionTests.swift
//  Go Transit-TrackerTests
//
//  Regression coverage for the "bus corridor search returns train results" bug:
//  a bus terminal/stop can share a legacy alias code with a nearby rail station
//  (`GOStationStopCodes.canonical`), and several resolvers used to check the
//  ambiguous rail-alias lookup *before* the stop catalog — silently swapping a
//  bus terminal for its neighbouring rail station and turning the whole search
//  into a train corridor. These tests pin: the pure alias table, the stop-kind
//  classification that search ranking/mode-filtering depends on, and the actual
//  resolver ordering fix in `GOStopSearchCatalog` / `ShellAddRouteModel`.
//

/// Overrides `getAllStops()` with an in-memory fixture so `GOStopSearchCatalog`
/// can be seeded deterministically without hitting the network.
private final class MockStopsGOTransitService: GOTransitService {
    private let json: Data

    /// Each entry mirrors one `/Stop/All` row: (LocationCode, PublicStopName, LocationType).
    init(entries: [(code: String, name: String, type: String)]) {
        let stopsJSON = entries.map {
            "{\"StopCode\":\"\($0.code)\",\"PublicStopName\":\"\($0.name)\",\"LocationType\":\"\($0.type)\"}"
        }.joined(separator: ",")
        json = Data("{\"Stops\":[\(stopsJSON)]}".utf8)
        super.init()
    }

    override func getAllStops() async throws -> StopListResponse {
        try JSONDecoder().decode(StopListResponse.self, from: json)
    }
}

private final class DelayedStopsGOTransitService: GOTransitService {
    let started = AsyncStream<Void>.makeStream()
    let release = AsyncStream<Void>.makeStream()
    private(set) var requests = 0

    override func getAllStops() async throws -> StopListResponse {
        requests += 1
        started.continuation.yield(())
        var gate = release.stream.makeAsyncIterator()
        _ = await gate.next()
        // Real /Stop/All shape: schedule LocationCode differs from PublicStopId.
        let json = #"{"Stations":{"Station":[{"LocationCode":"02519","PublicStopId":"102519","LocationName":"Guelph Central GO (updated)","LocationType":"Bus Stop"},{"LocationCode":"00201","PublicStopId":"100201","LocationName":"University of Guelph (updated)","LocationType":"Bus Stop"}]}}"#
        return try JSONDecoder().decode(StopListResponse.self, from: Data(json.utf8))
    }
}

private final class OfflineRouteStopsService: GOTransitService {
    let codes: [String]
    init(codes: [String] = ["02519", "00201", "01708", "00132"]) {
        self.codes = codes
        super.init()
    }
    override func getAllStops() async throws -> StopListResponse { throw APIError.noData }
    override func getScheduleByLine(date: String, lineCode: String, direction: String) async throws -> ScheduleLineResponse {
        let stops = codes.enumerated().map { ["Code": $0.element, "Order": $0.offset + 1] as [String: Any] }
        let body: [String: Any] = ["Lines": ["Line": [["Code": lineCode, "Direction": direction, "Type": "B", "Trip": [["Number": "29001", "Stops": stops]]]]]]
        return try JSONDecoder().decode(ScheduleLineResponse.self, from: JSONSerialization.data(withJSONObject: body))
    }
}

@MainActor
final class BusStopResolutionTests: XCTestCase {

    /// Seeds the shared stop-search catalog with a fixture and waits for the refresh
    /// to land. Each test fully replaces the catalog's entries before asserting, so
    /// tests are self-contained despite sharing the singleton.
    private func seedCatalog(_ entries: [(code: String, name: String, type: String)]) async {
        let mock = MockStopsGOTransitService(entries: entries)
        await GOStopSearchCatalog.shared.refresh(service: mock)
    }

    func testConcurrentDirectoryLoadsWaitForRouteStopNames() async {
        await seedCatalog([(code: "99999", name: "Unrelated cached stop", type: "Bus Stop")])
        let mock = DelayedStopsGOTransitService()
        let first = Task { await GOStopSearchCatalog.shared.refresh(service: mock) }
        var started = mock.started.stream.makeAsyncIterator()
        _ = await started.next()

        let secondStarted = AsyncStream<Void>.makeStream()
        let second = Task {
            secondStarted.continuation.yield(())
            await GOStopSearchCatalog.shared.refresh(service: mock)
            XCTAssertEqual(RouteStopsProvider.name(forStopCode: "02519"), "Guelph Central GO (updated)")
            XCTAssertEqual(RouteStopsProvider.name(forStopCode: "00201"), "University of Guelph (updated)")
            XCTAssertEqual(GOStopSearchCatalog.shared.entry(forCode: "2519")?.name, "Guelph Central GO (updated)")
        }
        var secondGate = secondStarted.stream.makeAsyncIterator()
        _ = await secondGate.next()
        mock.release.continuation.yield(())
        await first.value
        await second.value
        XCTAssertEqual(mock.requests, 1, "Concurrent name resolution must share the directory request")
    }

    func testRoute29NamesSurviveMissingDirectoryAndNetworkFailure() async throws {
        await seedCatalog([(code: "99999", name: "Unrelated cached stop", type: "Bus Stop")])
        let service = OfflineRouteStopsService()
        await GOStopSearchCatalog.shared.refresh(service: service)
        let stops = try await RouteStopsProvider.busStops(lineCode: "29", direction: "E", service: service)
        XCTAssertEqual(stops.map(\.name), ["Guelph Central GO", "University of Guelph", "Gordon St. @ Stone Rd.", "Square One"])
        XCTAssertEqual(stops.map(\.code), service.codes)
    }

    func testNumericCachedNamesUseBundledNamesAndLiveNamesTakePriority() async {
        await seedCatalog([(code: "02519", name: "02519", type: "Bus Stop")])
        XCTAssertEqual(RouteStopsProvider.name(forStopCode: "02519"), "Guelph Central GO")
        XCTAssertEqual(RouteStopsProvider.name(forStopCode: "2519"), "Guelph Central GO")
        await seedCatalog([(code: "02519", name: "Guelph Central GO relocated stop", type: "Bus Stop")])
        XCTAssertEqual(RouteStopsProvider.name(forStopCode: "02519"), "Guelph Central GO relocated stop")
    }

    func testUnresolvableRouteStopProducesRetryInsteadOfNumericRow() async {
        await seedCatalog([(code: "99999", name: "Unrelated cached stop", type: "Bus Stop")])
        do {
            _ = try await RouteStopsProvider.busStops(lineCode: "29", direction: "E", service: OfflineRouteStopsService(codes: ["999990"]))
            XCTFail("A stop with no name must not become a numeric search row")
        } catch RouteStopsProvider.ProviderError.missingStopNames {
            // The existing Search error state supplies Retry.
        } catch { XCTFail("Unexpected error: \(error)") }
    }

    // MARK: - Pure alias table (`GOStationStopCodes.canonical`)

    func testCanonicalStopCodeKnownAliases() {
        XCTAssertEqual(GOStation.canonicalStopCode(for: "MM"), "MI", "Mimico legacy alias")
        XCTAssertEqual(GOStation.canonicalStopCode(for: "BP"), "BR", "Brampton legacy alias — the exact code implicated in the bus/rail collision")
        XCTAssertEqual(GOStation.canonicalStopCode(for: "LG"), "LS", "Lisgar legacy alias")
    }

    func testCanonicalStopCodePassesThroughUnknownAndNumericCodes() {
        XCTAssertEqual(GOStation.canonicalStopCode(for: "UN"), "UN", "Official codes pass through unchanged")
        XCTAssertEqual(GOStation.canonicalStopCode(for: "00221"), "00221", "Numeric bus-stop codes are never rewritten")
        XCTAssertNil(GOStation.canonicalStopCode(for: nil))
        XCTAssertNil(GOStation.canonicalStopCode(for: ""))
    }

    // MARK: - `GOStopEntry.Kind` classification (drives mode filtering + rail/bus priority)

    func testGOStopEntryKindClassification() {
        XCTAssertEqual(GOStopEntry(code: "BR", name: "Brampton GO", type: "Train Station").kind, .trainStation)
        XCTAssertEqual(GOStopEntry(code: "UN", name: "Union Station GO", type: "Train & Bus Station").kind, .trainAndBusStation)
        XCTAssertEqual(GOStopEntry(code: "00221", name: "Brampton Bus Terminal", type: "Bus Terminal").kind, .busTerminal)
        XCTAssertEqual(GOStopEntry(code: "02799", name: "Main St @ Elm", type: "Bus Stop").kind, .busStop)
        XCTAssertEqual(GOStopEntry(code: "00132", name: "Square One P&R", type: "Park and Ride").kind, .parkAndRide)
    }

    func testGOStopEntryKindRailAndBusFlags() {
        XCTAssertTrue(GOStopEntry.Kind.trainStation.isRail)
        XCTAssertTrue(GOStopEntry.Kind.trainAndBusStation.isRail)
        XCTAssertFalse(GOStopEntry.Kind.busTerminal.isRail)
        XCTAssertFalse(GOStopEntry.Kind.busStop.isRail)
        XCTAssertFalse(GOStopEntry.Kind.parkAndRide.isRail)

        XCTAssertFalse(GOStopEntry.Kind.trainStation.servesBus)
        XCTAssertTrue(GOStopEntry.Kind.trainAndBusStation.servesBus)
        XCTAssertTrue(GOStopEntry.Kind.busTerminal.servesBus)
    }

    // MARK: - `RouteServiceMode.includesBuses`

    func testRouteServiceModeIncludesBuses() {
        XCTAssertFalse(RouteServiceMode.trains.includesBuses)
        XCTAssertTrue(RouteServiceMode.buses.includesBuses)
        XCTAssertTrue(RouteServiceMode.both.includesBuses)
    }

    // MARK: - The actual regression: catalog kind must win over the rail alias

    /// Reproduces the bug exactly: a bus-only catalog entry whose code ("BP") is a
    /// legacy *rail* alias for Brampton GO ("BR"). Before the fix, resolving by this
    /// code returned the rail station; the fix must return the bus terminal.
    func testGOStopSearchCatalogResolveStationPrefersBusEntryOverCollidingRailAlias() async {
        await seedCatalog([
            (code: "BP", name: "Brampton Bus Terminal", type: "Bus Terminal"),
        ])

        let resolved = GOStopSearchCatalog.shared.resolveStation(forCode: "BP")
        XCTAssertEqual(resolved?.stopCode, "BP", "Should keep the bus terminal's own code, not the rail alias")
        XCTAssertEqual(resolved?.name, "Brampton Bus Terminal")
        XCTAssertNotEqual(resolved?.name, "Brampton Innovation District GO", "Must not silently become the rail station")
    }

    func testGOStopSearchCatalogResolveStationStillResolvesRealBusNumericCodes() async {
        await seedCatalog([
            (code: "00221", name: "Brampton Bus Terminal", type: "Bus Terminal"),
            (code: "02300", name: "Union Station Bus Terminal", type: "Bus Terminal"),
        ])

        let from = GOStopSearchCatalog.shared.resolveStation(forCode: "00221")
        let to = GOStopSearchCatalog.shared.resolveStation(forCode: "02300")
        XCTAssertEqual(from?.name, "Brampton Bus Terminal")
        XCTAssertEqual(to?.name, "Union Station Bus Terminal")
    }

    func testGOStopSearchCatalogResolveStationStillResolvesRailCodesNormally() async {
        await seedCatalog([
            (code: "00221", name: "Brampton Bus Terminal", type: "Bus Terminal"),
        ])

        // "UN" isn't in the fixture at all — must fall through to the rail catalog/bundled list.
        let union = GOStopSearchCatalog.shared.resolveStation(forCode: "UN")
        XCTAssertEqual(union?.stopCode, "UN")
    }

    func testGOStopSearchCatalogResolveStationReturnsNilForUnknownCode() async {
        await seedCatalog([
            (code: "00221", name: "Brampton Bus Terminal", type: "Bus Terminal"),
        ])

        XCTAssertNil(GOStopSearchCatalog.shared.resolveStation(forCode: "ZZ-NOPE-99999"))
    }

    // MARK: - `ShellAddRouteModel.resolveStation(_ entry:)` — entry's own kind wins

    /// This is the resolver used the instant the rider taps a row in the search
    /// sheet, so it has the full `GOStopEntry` (kind included) — no catalog lookup
    /// should be needed to get this right.
    func testShellAddRouteModelResolveStationFromEntryTrustsKindOverRailAlias() {
        let model = ShellAddRouteModel()
        let entry = GOStopEntry(code: "BP", name: "Brampton Bus Terminal", type: "Bus Terminal")

        let resolved = model.resolveStation(entry)

        XCTAssertEqual(resolved.stopCode, "BP")
        XCTAssertEqual(resolved.name, "Brampton Bus Terminal")
        XCTAssertNotEqual(resolved.stopCode, "BR", "Must not resolve to the rail alias target")
    }

    func testShellAddRouteModelResolveStationFromEntryStillUsesRailCatalogForRailEntries() {
        let model = ShellAddRouteModel()
        let entry = GOStopEntry(code: "UN", name: "Union Station GO", type: "Train Station")

        let resolved = model.resolveStation(entry)

        XCTAssertEqual(resolved.stopCode, "UN")
        XCTAssertTrue(resolved.hasCoordinates, "Rail resolution should carry the real station coordinates")
    }

    // MARK: - `ShellAddRouteModel.resolveStation(forCode:)` — used when rehydrating a persisted code

    func testShellAddRouteModelResolveStationForCodeChecksCatalogBeforeRailAlias() async {
        await seedCatalog([
            (code: "BP", name: "Brampton Bus Terminal", type: "Bus Terminal"),
        ])
        let model = ShellAddRouteModel()

        let resolved = model.resolveStation(forCode: "BP")

        XCTAssertEqual(resolved.stopCode, "BP")
        XCTAssertEqual(resolved.name, "Brampton Bus Terminal")
    }

    // MARK: - `GoViewModel` service-mode primitives (underpin the "Routes tab wiped .both" fix)

    func testGoViewModelConfigureInitialServiceModeAppliesPersistedMode() {
        let defaults = UserDefaults(suiteName: "BusStopResolutionTests_ServiceMode_\(UUID().uuidString)")!
        let settings = AppSettings(defaults: defaults)
        settings.routeServiceMode = .both
        let vm = GoViewModel(settings: settings)

        // Mirrors `ShellSearchView.onAppear` after the fix: hydrate from whatever
        // Add Route just persisted, instead of hardcoding `.trains`.
        vm.configureInitialServiceMode(settings.routeServiceMode)

        XCTAssertEqual(vm.serviceMode, .both)
    }

    func testGoViewModelApplyServiceModeChangesModeAndIsIdempotent() {
        let defaults = UserDefaults(suiteName: "BusStopResolutionTests_ApplyMode_\(UUID().uuidString)")!
        let settings = AppSettings(defaults: defaults)
        let vm = GoViewModel(settings: settings)
        XCTAssertEqual(vm.serviceMode, .trains, "Default mode before any configuration")

        vm.applyServiceMode(.both)
        XCTAssertEqual(vm.serviceMode, .both)

        // Re-applying the same mode should be a no-op (no crash / no redundant state churn).
        vm.applyServiceMode(.both)
        XCTAssertEqual(vm.serviceMode, .both)
    }

    func testRouteServiceModePersistsAcrossAppSettingsInstances() {
        let suiteName = "BusStopResolutionTests_Persist_\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suiteName)!

        let first = AppSettings(defaults: defaults)
        first.routeServiceMode = .both

        // Simulating a fresh `AppSettings` read (e.g. next app launch / new view).
        let second = AppSettings(defaults: defaults)
        XCTAssertEqual(second.routeServiceMode, .both, "Mode set by Add Route must survive a reload from disk")
    }
}
