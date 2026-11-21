import XCTest
import UIKit
@testable import Go_Transit_Tracker

@MainActor
final class LaunchWordmarkTests: XCTestCase {
    func testStaticLaunchWordmarkMatchesAnimatedSplashTypographyAndPosition() throws {
        let controller = try XCTUnwrap(UIStoryboard(name: "LaunchScreen", bundle: Bundle(for: GoTransitAppDelegate.self)).instantiateInitialViewController())
        let view = try XCTUnwrap(controller.view)
        view.frame = CGRect(x: 0, y: 0, width: 414, height: 896)
        view.layoutIfNeeded()
        let label = try XCTUnwrap(view.subviews.compactMap { $0 as? UILabel }.first)
        XCTAssertEqual(label.text, "GO Transit\nWatch")
        XCTAssertEqual(label.font.fontName, GOSplashWordmarkTypography.uiFont().fontName)
        XCTAssertEqual(label.font.pointSize, GOSplashWordmarkTypography.pointSize)
        XCTAssertEqual(label.frame.minY, max(view.bounds.height * 0.155, 100), accuracy: 0.5)
    }
}
