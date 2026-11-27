import XCTest
@testable import Go_Transit_Tracker

/// A cached GTFS feed up to a week old is used at once; one over a day old is
/// refreshed in the background for the next search.
final class GTFSFeedRefreshTests: XCTestCase {
    private final class Recorder: @unchecked Sendable {
        private let lock = NSLock()
        private var parsed: [Data] = []
        private var fetches = 0
        func parse(_ data: Data) { lock.withLock { parsed.append(data) } }
        func fetch() { lock.withLock { fetches += 1 } }
        var parsedData: [Data] { lock.withLock { parsed } }
        var fetchCount: Int { lock.withLock { fetches } }
    }

    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("FeedRefresh-\(UUID())")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func schedule(file: URL, recorder: Recorder, newFeed: Data, delay: Duration) -> GOBusGTFSSchedule {
        GOBusGTFSSchedule(
            parseTrips: { data, _, _ in recorder.parse(data); return [] },
            fetchFeed: { request in
                recorder.fetch()
                try await Task.sleep(for: delay)
                let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (newFeed, response)
            },
            cacheFile: file
        )
    }

    private func modified(_ file: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
    }

    func testTwoDayOldFeedPlansAtOnceAndRefreshesAfterwards() async throws {
        let file = directory.appendingPathComponent("feed.zip")
        let oldFeed = Data("old".utf8), newFeed = Data("new".utf8)
        try oldFeed.write(to: file)
        let twoDaysAgo = Date().addingTimeInterval(-2 * 24 * 3600)
        try FileManager.default.setAttributes([.modificationDate: twoDaysAgo], ofItemAtPath: file.path)

        let recorder = Recorder()
        let gtfs = schedule(file: file, recorder: recorder, newFeed: newFeed, delay: .milliseconds(600))

        let started = Date()
        _ = try await gtfs.trips(on: Date())
        XCTAssertLessThan(Date().timeIntervalSince(started), 0.4, "No network wait for a usable cached feed")
        XCTAssertEqual(recorder.parsedData, [oldFeed], "The search plans with the cached copy")

        let deadline = Date().addingTimeInterval(5)
        while (try? Data(contentsOf: file)) != newFeed, Date() < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        XCTAssertEqual(try Data(contentsOf: file), newFeed, "The background refresh replaced the file")
        XCTAssertGreaterThan(try XCTUnwrap(modified(file)), twoDaysAgo.addingTimeInterval(24 * 3600),
                             "The file's date updated")
        XCTAssertEqual(recorder.fetchCount, 1)
    }

    func testFreshFeedIsNotRefetched() async throws {
        let file = directory.appendingPathComponent("feed.zip")
        try Data("fresh".utf8).write(to: file)
        let recorder = Recorder()
        let gtfs = schedule(file: file, recorder: recorder, newFeed: Data("new".utf8), delay: .zero)
        _ = try await gtfs.trips(on: Date())
        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(recorder.fetchCount, 0)
    }

    func testMissingOrWeekOldFeedWaitsForTheDownload() async throws {
        let file = directory.appendingPathComponent("feed.zip")
        let weekOld = Data("week-old".utf8), newFeed = Data("new".utf8)
        try weekOld.write(to: file)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-8 * 24 * 3600)],
                                              ofItemAtPath: file.path)
        let recorder = Recorder()
        let gtfs = schedule(file: file, recorder: recorder, newFeed: newFeed, delay: .milliseconds(100))
        _ = try await gtfs.trips(on: Date())
        XCTAssertEqual(recorder.parsedData, [newFeed], "A week-old feed isn't used for planning")

        let missing = directory.appendingPathComponent("none.zip")
        let other = Recorder()
        _ = try await schedule(file: missing, recorder: other, newFeed: newFeed, delay: .milliseconds(100)).trips(on: Date())
        XCTAssertEqual(other.parsedData, [newFeed])
    }

    func testPrewarmBuildsOnlyFromAFreshCachedFeedAndNeverDownloads() async throws {
        let recorder = Recorder()
        let missing = directory.appendingPathComponent("none.zip")
        let ran = await schedule(file: missing, recorder: recorder, newFeed: Data(), delay: .zero).prewarmNetworkIfCached(on: Date())
        XCTAssertFalse(ran, "No cached feed: nothing to prewarm")

        let stale = directory.appendingPathComponent("stale.zip")
        try Data("old".utf8).write(to: stale)
        try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-2 * 24 * 3600)],
                                              ofItemAtPath: stale.path)
        let ranStale = await schedule(file: stale, recorder: recorder, newFeed: Data(), delay: .zero).prewarmNetworkIfCached(on: Date())
        XCTAssertFalse(ranStale, "A feed over a day old isn't prewarmed")

        let fresh = directory.appendingPathComponent("fresh.zip")
        try Data("fresh".utf8).write(to: fresh)
        let ranFresh = await schedule(file: fresh, recorder: recorder, newFeed: Data(), delay: .zero).prewarmNetworkIfCached(on: Date())
        XCTAssertTrue(ranFresh, "A fresh cached feed is built ahead of the first search")

        try await Task.sleep(for: .milliseconds(100))
        XCTAssertEqual(recorder.fetchCount, 0, "A prewarm never downloads")
    }
}
