//
//  MetalPerformanceHUDSuppressor.swift
//  Go Transit-Tracker
//
//  Hides Apple’s Metal Performance HUD (FPS / GPU frame overlay) on dev builds
//  when taking App Store screenshots. The HUD is injected by Xcode or
//  Settings → Developer → Show Graphics HUD — not drawn by our UI.
//

import QuartzCore
import UIKit

enum MetalPerformanceHUDSuppressor {
    #if DEBUG
    static var isSuppressionEnabled: Bool {
        if ProcessInfo.processInfo.arguments.contains("-SuppressMetalHUD") { return true }
        return AppSettings.shared.debugSuppressMetalHUD
    }

    /// Walks the live window layer tree and disables the HUD on every `CAMetalLayer`
    /// (MapKit, Liquid Glass, etc.). Map layers appear asynchronously — call again after delays.
    static func reapplyIfNeeded() {
        guard isSuppressionEnabled else { return }
        applyNow()
        for delay in [0.35, 0.9, 1.6] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { applyNow() }
        }
    }

    private static func applyNow() {
        for scene in UIApplication.shared.connectedScenes {
            guard let windowScene = scene as? UIWindowScene else { continue }
            for window in windowScene.windows {
                disableHUD(in: window.layer)
            }
        }
    }

    private static func disableHUD(in layer: CALayer) {
        if let metal = layer as? CAMetalLayer {
            var props = metal.developerHUDProperties ?? [:]
            props["mode"] = "disabled"
            props["logging"] = "disabled"
            metal.developerHUDProperties = props
        }
        layer.sublayers?.forEach { disableHUD(in: $0) }
    }
    #else
    static func reapplyIfNeeded() {}
    #endif
}
