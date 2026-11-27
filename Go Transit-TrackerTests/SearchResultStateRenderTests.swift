import SwiftUI
import XCTest
@testable import Go_Transit_Tracker

/// Renders the search result states (4.5) so they can be checked by eye:
/// loading, rows still loading, thin with a failed source. Images are attached
/// to the test result.
@MainActor
final class SearchResultStateRenderTests: XCTestCase {
    private func sampleRow(_ time: String, _ line: String) -> some View {
        HStack {
            Text(time).font(.system(size: 22, weight: .semibold)).monospacedDigit()
            Text(line).font(.system(size: 14)).foregroundStyle(ShellTheme.secondaryText)
            Spacer()
            Text("49 min").font(.system(size: 14)).foregroundStyle(ShellTheme.secondaryText)
        }
        .padding(.horizontal, ShellTheme.horizontalPadding)
        .padding(.vertical, 14)
    }

    @ViewBuilder
    private func state(_ name: String) -> some View {
        switch name {
        case "loading":
            ForEach(0..<4, id: \.self) { _ in ShellScheduleSkeletonRow() }
        case "rowsStillLoading":
            sampleRow("4:03", "Lakeshore East")
            Divider()
            ShellSearchFindingMoreRow()
        default:
            sampleRow("4:03", "Lakeshore East")
            Divider()
            ShellSearchFewerTripsNote {}
        }
    }

    private func render(_ name: String, scheme: ColorScheme, size: DynamicTypeSize, locale: String = "en") throws {
        let view = VStack(alignment: .leading, spacing: 0) { state(name) }
            .frame(width: 393)
            .background(ShellTheme.sheetBackground)
            .environment(\.colorScheme, scheme)
            .environment(\.dynamicTypeSize, size)
            .environment(\.locale, Locale(identifier: locale))
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        let image = try XCTUnwrap(renderer.uiImage, "\(name) didn't render")
        XCTAssertGreaterThan(image.size.height, 20)
        let attachment = XCTAttachment(image: image)
        attachment.name = "\(name)-\(locale)-\(scheme == .dark ? "dark" : "light")-\(size == .large ? "default" : "xxxLarge")"
        attachment.lifetime = .keepAlways
        add(attachment)
    }

    func testRenderResultStates() throws {
        for name in ["loading", "rowsStillLoading", "thinWithFailure"] {
            for scheme in [ColorScheme.light, .dark] {
                try render(name, scheme: scheme, size: .large)
            }
            try render(name, scheme: .light, size: .xxxLarge)
        }
    }

    /// The longest translations must fit the rows (5.1).
    func testRenderLongestTranslations() throws {
        for locale in ["fr-CA", "hi", "pa"] {
            for name in ["rowsStillLoading", "thinWithFailure"] {
                try render(name, scheme: .light, size: .xxxLarge, locale: locale)
            }
        }
    }
}
