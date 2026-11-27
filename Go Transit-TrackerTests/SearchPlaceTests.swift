import CoreLocation
import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class SearchPlaceTests: XCTestCase {
    private let here = CLLocation(latitude: 43.65, longitude: -79.40)

    private func stop(_ code: String, _ type: String, _ metres: Double) -> PlaceStop {
        PlaceStop(entry: GOStopEntry(code: code, name: code, type: type), distance: metres)
    }

    func testStopsAreNearestFirstInRangeAndUnique() {
        let entries = [GOStopEntry(code: "A", name: "Far", type: "Bus Stop"), GOStopEntry(code: "B", name: "Near", type: "Bus Stop"),
                       GOStopEntry(code: "C", name: "near", type: "Bus Stop"), GOStopEntry(code: "D", name: "Rail", type: "Train Station")]
        let points: [String: (latitude: Double, longitude: Double)] = ["A": (45, -79.4), "B": (43.651, -79.4), "C": (43.652, -79.4), "D": (43.66, -79.4)]
        XCTAssertEqual(GOStopProximity.stops(near: here, entries: entries) { points[$0] }.map(\.entry.code), ["B", "D"])
        XCTAssertEqual(GOStopProximity.stops(near: here, entries: entries, mode: .trains) { points[$0] }.map(\.entry.code), ["D"])
    }

    func testHubWinsOnlyWhenAlmostAsClose() {
        XCTAssertEqual(GOStopProximity.best(of: [stop("B", "Bus Stop", 100), stop("T", "Bus Terminal", 450)])?.entry.code, "T")
        XCTAssertEqual(GOStopProximity.best(of: [stop("B", "Bus Stop", 100), stop("T", "Bus Terminal", 600)])?.entry.code, "B")
        XCTAssertEqual(GOStopProximity.best(of: [stop("B", "Bus Stop", 100), stop("T", "Bus Terminal", 600)], excluding: "B")?.entry.code, "T")
    }

    private func settings() -> AppSettings {
        AppSettings(defaults: UserDefaults(suiteName: "SearchPlaceTests.\(UUID().uuidString)")!)
    }

    func testBusFavouritesAreSeparateFromTrainsAndCapped() {
        let settings = settings()
        XCTAssertTrue(settings.toggleFavoriteBusRoute(from: "a", to: "b"))
        XCTAssertTrue(settings.isFavoriteBusRoute(from: "a", to: "b"))
        XCTAssertFalse(settings.isFavoriteRoute(from: "a", to: "b"))
        XCTAssertFalse(settings.toggleFavoriteBusRoute(from: "a", to: "b"))
        for index in 0..<12 { settings.toggleFavoriteBusRoute(from: "\(index)", to: "x") }
        XCTAssertEqual(settings.favoriteBusRouteKeys.count, AppSettings.favoriteRouteLimit)
        XCTAssertEqual(settings.favoriteBusRouteKeys.first, "11|x")
    }

    func testClearHistoryKeepsFavouritePlaces() {
        let defaults = UserDefaults(suiteName: "SearchPlaceTests.\(UUID().uuidString)")!
        let settings = AppSettings(defaults: defaults)
        let place = SearchPlace(name: "Home", address: "", latitude: 43, longitude: -79)
        settings.toggleFavoritePlace(place)
        settings.recordRecentPlace(place)
        settings.recordRecentPlace(place)
        XCTAssertEqual(settings.recentPlaces.count, 1)
        settings.clearShellRecentSearches()
        XCTAssertTrue(settings.recentPlaces.isEmpty)
        XCTAssertEqual(AppSettings(defaults: defaults).favoritePlaces, [place])
    }

    func testDirectionsFillToThenFromThenSwap() async throws {
        // Other tests leave a small fake stop list in the shared catalog.
        try XCTSkipIf(GOStopSearchCatalog.shared.entries.count < 100)
        let model = ShellAddRouteModel()
        let union = SearchPlace(name: "Union Station", address: "", latitude: 0, longitude: 0, stopCode: "UN")
        let house = SearchPlace(name: "House", address: "", latitude: 43.6866, longitude: -79.7645)
        await model.directions(to: union, from: nil)
        XCTAssertEqual(model.step, .corridorFrom)
        XCTAssertNotNil(model.pendingTo)
        await model.choose(house, isFrom: true)
        XCTAssertEqual(model.step, .result)
        XCTAssertEqual(model.result?.toCode, "UN")
        XCTAssertEqual(model.fromTitle, "House")
        XCTAssertNotEqual(model.result?.fromCode, "UN")
        model.swapCorridorResult()
        XCTAssertEqual(model.result?.fromCode, "UN")
        XCTAssertEqual(model.toTitle, "House")
        model.reset()
        XCTAssertNil(model.fromEndpoint)
        XCTAssertNil(model.toEndpoint)
    }

    func testPlaceMustBeInTheTownThatWasTapped() {
        XCTAssertEqual(PlaceSearchService.match([["Paris"], ["Brampton"]], subtitle: "Brampton, ON, Canada"), 1)
        XCTAssertNil(PlaceSearchService.match([["Paris"]], subtitle: "Brampton, ON, Canada"))
        XCTAssertEqual(PlaceSearchService.match([["Brampton"]], subtitle: "2100 Bovaird Dr E, Brampton ON L6R 3J7, Canada"), 0)
        XCTAssertEqual(PlaceSearchService.match([["Brampton"]], subtitle: "Canada"), 0)
        XCTAssertNil(PlaceSearchService.match([], subtitle: "Canada"))
    }

    func testRotatingPromptKeepsTheSharedWord() {
        let english = ShellRotatingSearchPrompt.split(["Search bus number", "Search routes", "Search a place"])
        XCTAssertEqual(english.prefix, "Search ")
        XCTAssertEqual(english.middles, ["bus number", "routes", "a place"])
        XCTAssertEqual(english.suffix, "")
        let hindi = ShellRotatingSearchPrompt.split(["बस नंबर खोजें", "रूट खोजें", "स्थान खोजें"])
        XCTAssertEqual(hindi.suffix, " खोजें")
        XCTAssertEqual(hindi.middles, ["बस नंबर", "रूट", "स्थान"])
        let chinese = ShellRotatingSearchPrompt.split(["搜索巴士号码", "搜索路线", "搜索地点"])
        XCTAssertEqual(chinese.prefix, "搜索")
    }

    func testTripTimeFiltersAndPicksTheDay() {
        let calendar = Calendar.current
        let now = calendar.date(from: DateComponents(year: 2026, month: 11, day: 24, hour: 10))!
        let five = now.addingTimeInterval(7 * 3600)
        XCTAssertTrue(SearchTripTime.departAt(five).allows(depart: five, arrive: five.addingTimeInterval(60)))
        XCTAssertFalse(SearchTripTime.departAt(five).allows(depart: five.addingTimeInterval(-60), arrive: five))
        XCTAssertTrue(SearchTripTime.arriveBy(five).allows(depart: now, arrive: five))
        XCTAssertFalse(SearchTripTime.arriveBy(five).allows(depart: now, arrive: five.addingTimeInterval(60)))
        let oneAM = calendar.date(from: DateComponents(year: 2026, month: 11, day: 25, hour: 1))!
        XCTAssertTrue(calendar.isDate(SearchTripTime.arriveBy(oneAM).serviceDay(now: now), inSameDayAs: now), "Leave the evening before")
        XCTAssertTrue(calendar.isDate(SearchTripTime.departAt(oneAM).serviceDay(now: now), inSameDayAs: oneAM))
        XCTAssertEqual(SearchTripTime.departAt(now).current(at: five), .now)
        XCTAssertEqual(SearchTripTime.departAt(five).current(at: now), .departAt(five))
    }

    func testChosenTimeMovesTheSearchDayAndResets() {
        let model = ShellAddRouteModel()
        let later = Date().addingTimeInterval(3 * 86_400)
        model.setTripTime(.departAt(later))
        XCTAssertTrue(Calendar.current.isDate(model.selectedDate, inSameDayAs: later))
        model.reset()
        XCTAssertEqual(model.tripTime, .now)
        XCTAssertTrue(Calendar.current.isDateInToday(model.selectedDate))
    }

    func testFarStopsNeedARide() {
        XCTAssertEqual(PlaceAccess(distance: 800).mode, .walk)
        XCTAssertEqual(PlaceAccess(distance: 800).minutes, 13)
        XCTAssertEqual(PlaceAccess(distance: 2200).mode, .ride)
    }

    func testWholeTripDecidesTheStop() {
        let walk = PlaceTripPlanner.Candidate(code: "B", access: PlaceAccess(distance: 800))
        let ride = PlaceTripPlanner.Candidate(code: "R", access: PlaceAccess(distance: 3000))
        let stop = PlaceTripPlanner.Candidate(code: "U", access: nil)
        // A 90 minute local bus with two changes loses to a 40 minute train after a short ride.
        let bus = PlaceTripPlanner.cost((20 * 60, 110 * 60, 2), from: walk, to: stop, base: 0, arriveBy: false)
        let train = PlaceTripPlanner.cost((20 * 60, 60 * 60, 0), from: ride, to: stop, base: 0, arriveBy: false)
        XCTAssertLessThan(try XCTUnwrap(train), try XCTUnwrap(bus))
        XCTAssertNil(PlaceTripPlanner.cost((5 * 60, 60 * 60, 0), from: walk, to: stop, base: 0, arriveBy: false), "Can't walk there in time")
        XCTAssertNil(PlaceTripPlanner.cost((0, 3600, 0), from: stop, to: walk, base: 3600, arriveBy: true), "Must include the walk after")
    }

    func testMapsLinksFillInBothEnds() throws {
        let home = RideEnd(name: "20 Stokes Rd", latitude: 43.66, longitude: -79.76)
        let me = RideEnd(name: "Current location", latitude: 43.66, longitude: -79.76, isCurrentLocation: true)
        let stop = RideEnd(name: "Brampton GO", latitude: 43.687, longitude: -79.763)
        func query(_ url: URL?) throws -> [String: String] {
            let items = try XCTUnwrap(URLComponents(url: XCTUnwrap(url), resolvingAgainstBaseURL: false)?.queryItems)
            return Dictionary(items.map { ($0.name, $0.value ?? "") }, uniquingKeysWith: { $1 })
        }
        let google = try query(RideLinks.googleMaps(from: home, to: stop, travel: .drive))
        XCTAssertEqual(google["origin"], "43.66,-79.76")
        XCTAssertEqual(google["destination"], "43.687,-79.763")
        XCTAssertNil(try query(RideLinks.googleMaps(from: me, to: stop, travel: .walk))["origin"], "The map app uses the live position")
    }

    func testPlaceEventsCarryNothing() {
        XCTAssertTrue(Mirror(reflecting: AppAnalytics.Event.searchPlaceChosen).children.isEmpty)
    }

    func testServiceAreaCoversTheNetwork() {
        let area = PlaceSearchService.serviceArea
        for entry in GOStopSearchCatalog.shared.entries {
            guard let point = GOStopCoordinateDirectory.coordinate(forCode: entry.code) else { continue }
            XCTAssertLessThanOrEqual(abs(point.latitude - area.center.latitude), area.span.latitudeDelta / 2, entry.name)
            XCTAssertLessThanOrEqual(abs(point.longitude - area.center.longitude), area.span.longitudeDelta / 2, entry.name)
        }
    }
}
