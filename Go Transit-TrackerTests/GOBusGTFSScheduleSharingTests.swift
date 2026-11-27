import XCTest
import CoreLocation
@testable import Go_Transit_Tracker

/// Concurrent callers must share one parse of the GTFS zip per day, and road-shape
/// requests that arrive mid-scan must share one follow-up scan
/// (docs/perf/trip-detail-hang-2026-11.md: N bus lines started N parses).
final class GOBusGTFSScheduleSharingTests: XCTestCase {
    private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var counts: [String: Int] = [:]
        private var batches: [[String]] = []

        func hit(_ name: String) { lock.withLock { counts[name, default: 0] += 1 } }
        func count(_ name: String) -> Int { lock.withLock { counts[name, default: 0] } }
        func record(_ ids: [String]) { lock.withLock { batches.append(ids.sorted()) } }
        var scannedBatches: [[String]] { lock.withLock { batches } }
    }

    private func request(_ id: String, day: Date) -> GOBusMapGeometry.Request {
        GOBusMapGeometry.Request(id: id, number: id, line: "15", date: day, from: "A", to: "B")
    }

    func testConcurrentDayRequestsShareOneParse() async throws {
        let counter = Counter()
        let schedule = GOBusGTFSSchedule(
            loadFeed: { counter.hit("feed"); return Data([1]) },
            parseTrips: { _, _, rail in
                counter.hit(rail ? "parse-rail" : "parse-bus")
                Thread.sleep(forTimeInterval: 0.2)
                return []
            }
        )
        let day = Date()
        try await withThrowingTaskGroup(of: [BusRouteTrip].self) { group in
            for _ in 0..<8 { group.addTask { try await schedule.trips(on: day) } }
            group.addTask { try await schedule.trips(on: day, rail: true) }
            for try await _ in group {}
        }
        XCTAssertEqual(counter.count("parse-bus"), 1, "8 bus callers share one parse")
        XCTAssertEqual(counter.count("parse-rail"), 1, "The rail timetable is its own day key")

        _ = try await schedule.trips(on: day)
        XCTAssertEqual(counter.count("parse-bus"), 1, "A finished parse is cached")
    }

    func testRequestsArrivingMidScanShareTheNextScan() async throws {
        let counter = Counter()
        let schedule = GOBusGTFSSchedule(
            loadFeed: { Data([1]) },
            scanPaths: { _, requests in
                counter.record(requests.map(\.id))
                Thread.sleep(forTimeInterval: 0.3)
                return Dictionary(uniqueKeysWithValues: requests.map {
                    ($0.id, [CLLocationCoordinate2D(latitude: 43, longitude: -79), CLLocationCoordinate2D(latitude: 43.1, longitude: -79.1)])
                })
            }
        )
        let day = Date()
        let results = try await withThrowingTaskGroup(of: [String: [CLLocationCoordinate2D]].self) { group in
            group.addTask { try await schedule.mapPaths(for: [self.request("a", day: day)]) }
            try await Task.sleep(for: .milliseconds(50))
            for id in ["b", "c", "d"] {
                group.addTask { try await schedule.mapPaths(for: [self.request(id, day: day), self.request("a", day: day)]) }
            }
            var all: [[String: [CLLocationCoordinate2D]]] = []
            for try await result in group { all.append(result) }
            return all
        }
        let batches = counter.scannedBatches
        XCTAssertLessThanOrEqual(batches.count, 2, "Mid-scan requests are batched: \(batches)")
        XCTAssertEqual(batches.flatMap { $0 }.sorted(), ["a", "b", "c", "d"], "Each shape is scanned once")
        XCTAssertTrue(results.allSatisfy { $0.values.allSatisfy { $0.count == 2 } })
    }

    func testFeedFailureReachesEveryWaiter() async {
        let schedule = GOBusGTFSSchedule(loadFeed: { throw URLError(.notConnectedToInternet) })
        do {
            _ = try await schedule.mapPaths(for: [request("a", day: Date())])
            XCTFail("Expected the feed error")
        } catch {}
        do {
            _ = try await schedule.trips(on: Date())
            XCTFail("Expected the feed error")
        } catch {}
    }
}
