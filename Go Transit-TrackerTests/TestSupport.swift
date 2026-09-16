import Foundation
import XCTest

/// Locates bundled JSON under `TestFixtures/`.
enum TestFixtures {
    private final class BundleToken: NSObject {}

    static func url(named name: String) throws -> URL {
        let bundle = Bundle(for: BundleToken.self)
        if let url = bundle.url(forResource: name, withExtension: "json", subdirectory: "TestFixtures") {
            return url
        }
        if let url = bundle.url(forResource: name, withExtension: "json") {
            return url
        }
        throw NSError(
            domain: "TestFixtures",
            code: 1,
            userInfo: [NSLocalizedDescriptionKey: "Missing TestFixtures/\(name).json in test bundle"]
        )
    }

    static func data(named name: String) throws -> Data {
        try Data(contentsOf: url(named: name))
    }

    static func decodeJSON<T: Decodable>(_ type: T.Type, named name: String) throws -> T {
        let decoder = JSONDecoder()
        return try decoder.decode(type, from: data(named: name))
    }
}
