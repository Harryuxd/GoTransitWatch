import SwiftUI
import UIKit
import XCTest
@testable import Go_Transit_Tracker

@MainActor
final class PaywallLayoutTests: XCTestCase {
    func testPurchaseButtonStaysAtBottomOfPhoneAndPadViewport() async throws {
        let manager = EntitlementManager(productLoader: { _ in [] })
        await manager.loadProducts()
        for size in [CGSize(width: 393, height: 852), CGSize(width: 420, height: 1100)] {
            let controller = UIHostingController(rootView:
                ProPaywallView(source: .fullSchedule).environmentObject(manager))
            let window = UIWindow(frame: CGRect(origin: .zero, size: size))
            window.rootViewController = controller
            window.makeKeyAndVisible()
            controller.view.frame = window.bounds
            controller.view.setNeedsLayout()
            controller.view.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(300))
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
                controller.view.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
            }
            let attachment = XCTAttachment(image: image)
            attachment.name = "Paywall-\(Int(size.width))x\(Int(size.height))"
            attachment.lifetime = .keepAlways
            add(attachment)
            let file = FileManager.default.temporaryDirectory.appendingPathComponent("Paywall-\(Int(size.width))x\(Int(size.height)).png")
            try image.pngData()?.write(to: file)
            print("PAYWALL_LAYOUT_IMAGE=\(file.path)")

            // The solid gold CTA spans most of the viewport width. Its last gold
            // row must be near the bottom, even when the price error wraps.
            let cgImage = try XCTUnwrap(image.cgImage)
            let width = cgImage.width, height = cgImage.height
            var pixels = [UInt8](repeating: 0, count: width * height * 4)
            let context = try XCTUnwrap(CGContext(data: &pixels, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: width * 4, space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))
            let goldRows = (0..<height).filter { y in
                let count = (0..<width).filter { x in
                    let index = (y * width + x) * 4
                    return pixels[index] > 225 && pixels[index + 1] > 170 && pixels[index + 2] < 170
                }.count
                return count > width * 2 / 3
            }
            let lastGoldRow = try XCTUnwrap(goldRows.last, "CTA must be visible")
            XCTAssertGreaterThan(lastGoldRow, height - 110, "Purchase CTA floated above the bottom safe area")
            window.isHidden = true
        }
    }
}
