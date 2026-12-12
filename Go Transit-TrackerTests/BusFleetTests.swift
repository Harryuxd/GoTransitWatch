import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class BusFleetTests: XCTestCase {
    func testLiveVehicleJoin() throws {
        let data = Data("""
        {"entity":[
          {"vehicle":{"trip":{"trip_id":"20261211-41-41460"},"vehicle":{"id":"5066"},"timestamp":1000}},
          {"vehicle":{"trip":{"trip_id":"20261211-41-41480"},"vehicle":{"id":"8424"},"timestamp":1000}},
          {"vehicle":{"trip":{"trip_id":"20261211-11-11111"},"vehicle":{"id":"2606"},"timestamp":400}},
          {"vehicle":{"trip":{"trip_id":"20261211-21-21212"},"vehicle":{"id":"5018"},"timestamp":990}},
          {"vehicle":{"trip":{"trip_id":"20261211-21-21212"},"vehicle":{"id":"8561"},"timestamp":999}},
          {"vehicle":{"trip":{"trip_id":"20261211-LW-41460"},"vehicle":{"id":"8561"},"timestamp":1000}},
          {"vehicle":null}
        ]}
        """.utf8)
        let index = try JSONDecoder().decode(BusFleetFeed.self, from: data).index(now: 1000)
        XCTAssertEqual(index.lookup(line: "41 ", trip: "41460"), "coach")
        XCTAssertEqual(index.lookup(line: "41", trip: "41480"), "double")
        XCTAssertEqual(index.lookup(line: "40", trip: "41480"), "unknown")
        XCTAssertEqual(index.lookup(line: "11", trip: "11111"), "unknown")
        XCTAssertEqual(index.lookup(line: "21", trip: "21212"), "unknown")
        XCTAssertEqual(BusFleetIndex.body(number: "2606"), "coach")
        XCTAssertEqual(BusFleetIndex.body(number: "5018"), "coach")
        XCTAssertEqual(BusFleetIndex.body(number: "8561"), "double")
        XCTAssertEqual(BusFleetIndex.body(number: "71"), "unknown")
    }
}
