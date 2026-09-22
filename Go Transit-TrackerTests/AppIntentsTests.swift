//
//  AppIntentsTests.swift
//  Go Transit-TrackerTests
//
//  Tests for App Intents entities, queries, and commuter helpers.
//

import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class AppIntentsTests: XCTestCase {

    func testGOLineEntityQuerySuggested() async throws {
        let query = GOLineEntityQuery()
        let suggested = try await query.suggestedEntities()
        XCTAssertFalse(suggested.isEmpty, "Suggested lines should not be empty")

        let codes = Set(suggested.map(\.id))
        XCTAssertTrue(codes.contains("LW"), "Should suggest Lakeshore West")
        XCTAssertTrue(codes.contains("KI"), "Should suggest Kitchener")
        XCTAssertTrue(codes.contains("MI"), "Should suggest Milton")
    }

    func testGOLineEntityQueryMatching() async throws {
        let query = GOLineEntityQuery()

        let lakeshore = try await query.entities(matching: "lakeshore")
        XCTAssertFalse(lakeshore.isEmpty)
        XCTAssertTrue(lakeshore.contains { $0.id == "LW" || $0.id == "LE" })

        let kitchener = try await query.entities(matching: "KI")
        XCTAssertEqual(kitchener.first?.id, "KI")
    }

    func testGOStationEntityQuerySuggested() async throws {
        let query = GOStationEntityQuery()
        let suggested = try await query.suggestedEntities()
        XCTAssertFalse(suggested.isEmpty)

        let codes = Set(suggested.map(\.id))
        XCTAssertTrue(codes.contains("UN"), "Should suggest Union")
        XCTAssertTrue(codes.contains("OA"), "Should suggest Oakville")
        XCTAssertTrue(codes.contains("BR"), "Should suggest Brampton")
    }

    func testGOStationEntityQueryMatching() async throws {
        let query = GOStationEntityQuery()

        let union = try await query.entities(matching: "Union")
        XCTAssertFalse(union.isEmpty)
        XCTAssertEqual(union.first?.id, "UN")

        let oakville = try await query.entities(matching: "Oakville")
        XCTAssertFalse(oakville.isEmpty)
        XCTAssertEqual(oakville.first?.id, "OA")
    }

    func testSwapCommuteRouteIntent() async throws {
        let settings = AppSettings.shared
        settings.lastFromStopCode = "OA"
        settings.lastToStopCode = "UN"

        let intent = SwapCommuteRouteIntent()
        let result = try await intent.perform()

        XCTAssertEqual(settings.lastFromStopCode, "UN")
        XCTAssertEqual(settings.lastToStopCode, "OA")
        XCTAssertTrue(result.value?.contains("Union") == true || result.value?.contains("Oakville") == true)

        // Swap back
        _ = try await intent.perform()
        XCTAssertEqual(settings.lastFromStopCode, "OA")
        XCTAssertEqual(settings.lastToStopCode, "UN")
    }

    func testGOAssistantToolsResolveStopCode() {
        XCTAssertEqual(GOAssistantTools.resolveStopCode("Union Station"), "UN")
        XCTAssertEqual(GOAssistantTools.resolveStopCode("union"), "UN")
        XCTAssertEqual(GOAssistantTools.resolveStopCode("Oakville GO"), "OA")
        XCTAssertEqual(GOAssistantTools.resolveStopCode("exhibition"), "EX")
        XCTAssertEqual(GOAssistantTools.resolveStopCode("bramalea"), "BE")
    }

    func testUPExpressDirectionParam() {
        XCTAssertEqual(UPExpressDirectionParam.toPearson.rawValue, "toPearson")
        XCTAssertEqual(UPExpressDirectionParam.toUnion.rawValue, "toUnion")
    }
}
