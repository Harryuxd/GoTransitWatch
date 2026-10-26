import XCTest
import SwiftUI
import UIKit
@testable import Go_Transit_Tracker

@MainActor
final class ShellSheetPresentationTests: XCTestCase {
    func testClosingAnOpenSecondaryPanePreservesItsOverlayAtFullHeight() {
        let navigation = AppShellNavigationModel()
        navigation.updateSecondaryPaneLayout(isWide: true)
        navigation.pushOverlay(.serviceAlertsInbox)
        navigation.updateSecondaryPaneLayout(isWide: false)

        XCTAssertFalse(navigation.usesSecondaryPane)
        XCTAssertEqual(navigation.shellOverlays.last, .serviceAlertsInbox)
        XCTAssertTrue(navigation.expandsSecondarySheetAfterClosing)
        navigation.updateSecondaryPaneLayout(isWide: false)
        XCTAssertTrue(navigation.expandsSecondarySheetAfterClosing)

        navigation.popOverlay()
        XCTAssertFalse(navigation.expandsSecondarySheetAfterClosing)
    }

    func testClosingSettingsExpandsItButAnEmptyPaneDoesNot() {
        let navigation = AppShellNavigationModel()
        navigation.updateSecondaryPaneLayout(isWide: true)
        navigation.isPresentingSettings = true
        navigation.updateSecondaryPaneLayout(isWide: false)
        XCTAssertTrue(navigation.isPresentingSettings)
        XCTAssertTrue(navigation.expandsSecondarySheetAfterClosing)

        navigation.isPresentingSettings = false
        navigation.updateSecondaryPaneLayout(isWide: true)
        navigation.updateSecondaryPaneLayout(isWide: false)
        XCTAssertFalse(navigation.expandsSecondarySheetAfterClosing)
    }

    func testIPadSheetsAndNestedSheetsStayBottomLeft() async throws {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first,
              scene.traitCollection.userInterfaceIdiom == .pad else {
            throw XCTSkip("Sheet placement requires an iPad simulator")
        }
        let previousKeyWindow = scene.windows.first(where: \.isKeyWindow)
        let state = SheetProbeState()
        let host = UIHostingController(rootView: SheetProbeRoot(state: state))
        let window = UIWindow(windowScene: scene)
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer {
            host.dismiss(animated: false)
            window.isHidden = true
            window.rootViewController = nil
            previousKeyWindow?.makeKey()
        }
        let first = try await waitForSheet(on: host)
        assertBottomLeft(first, in: window)
        state.nested = true
        let nested = try await waitForSheet(on: first)
        assertBottomLeft(nested, in: window)
    }

    private func waitForSheet(on presenter: UIViewController) async throws -> UIViewController {
        for _ in 0..<60 {
            if let presented = presenter.presentedViewController,
               !presented.isBeingPresented,
               let sheet = presented.presentationController as? UISheetPresentationController,
               sheet.sourceView != nil {
                presented.view.window?.layoutIfNeeded()
                return presented
            }
            try await Task.sleep(for: .milliseconds(100))
        }
        XCTFail("Expected a native sheet with the shared panel anchor")
        throw NSError(domain: "SheetPlacement", code: 1)
    }

    private func assertBottomLeft(_ controller: UIViewController, in window: UIWindow,
                                  file: StaticString = #filePath, line: UInt = #line) {
        let frame = controller.view.convert(controller.view.bounds, to: window)
        XCTAssertLessThan(frame.minX, 60, "Sheet should align with the left panel", file: file, line: line)
        XCTAssertGreaterThan(frame.maxY, window.bounds.maxY - 100,
                             "Short sheets should stay near the bottom edge", file: file, line: line)
        XCTAssertEqual(controller.preferredContentSize.width, 420, accuracy: 1,
                       "Nested panels should retain the main panel width", file: file, line: line)
    }
}

@MainActor
private final class SheetProbeState: ObservableObject {
    @Published var first = true
    @Published var nested = false
}

private struct SheetProbeRoot: View {
    @ObservedObject var state: SheetProbeState
    var body: some View {
        Color.clear
            .frame(width: 420, height: 600)
            .background(ShellIPadSheetAnchor())
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            .shellSheet(isPresented: $state.first) {
                Text("First sheet")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .presentationDetents([.height(300)])
                    .shellSheet(isPresented: $state.nested) {
                        Text("Nested sheet")
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                            .presentationDetents([.height(250)])
                    }
            }
    }
}
