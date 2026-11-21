//
//  BrandLogos.swift
//  Go Transit-Tracker
//
//  Bundled carrier marks (GO Transit monogram, VIA Rail chevrons) and small
//  SwiftUI helpers for amenity chips, ticket CTAs, and station connections.
//  GO Transit uses the green mark in light mode and the white mark on ink/dark UI.
//  Assets are transparent PNGs derived from the official interlocking GO monogram.
//

import SwiftUI

/// Asset catalog names for official-looking carrier logos shipped with the app.
enum BrandLogoAsset {
    /// Green GO monogram — light backgrounds.
    static let goTransitLight = "GO_Transit"
    /// White GO monogram — dark / ink backgrounds.
    static let goTransitDark = "GO_Transit_white"
    static let viaRail = "VIA_Rail"
    static let upExpress = "UPExpressLogo"

    /// Picks the GO mark for the active color scheme (matches Metrolinx white/black swap).
    static func goTransit(for colorScheme: ColorScheme) -> String {
        colorScheme == .dark ? goTransitDark : goTransitLight
    }
}

/// GO Transit logo that follows light vs dark appearance automatically.
struct GOTransitLogoImage: View {
    @Environment(\.colorScheme) private var colorScheme
    var height: CGFloat = 16

    var body: some View {
        BrandLogoImage(
            assetName: BrandLogoAsset.goTransit(for: colorScheme),
            height: height
        )
        .accessibilityLabel("GO Transit")
    }
}

/// Compact logo image sized for chips, headers, and inline labels.
struct BrandLogoImage: View {
    let assetName: String
    var height: CGFloat = 16

    var body: some View {
        Image(assetName)
            .resizable()
            .scaledToFit()
            .frame(height: height)
            .accessibilityHidden(true)
    }
}

extension BrandLogoAsset {
    /// Carrier kind inferred from connection / amenity copy.
    enum Carrier {
        case goTransit
        case viaRail
        case upExpress
        case miWay, ttc, yrt, durham, oakville, brampton
    }

    /// Maps free-text connection / amenity names onto a carrier when obvious.
    static func carrier(matching raw: String) -> Carrier? {
        let text = raw.lowercased()
        if text.contains("up express") || text.contains("upexpress") || text.contains("up-express") || text.contains("union pearson") || text == "up" {
            return .upExpress
        }
        if text.contains("miway") || text.contains("mississauga transit") { return .miWay }
        if text.contains("ttc") || text.contains("toronto transit") { return .ttc }
        if text.contains("yrt") || text.contains("york region transit") || text.contains("viva") { return .yrt }
        if text.contains("durham") || text == "drt" { return .durham }
        if text.contains("oakville") { return .oakville }
        if text.contains("brampton transit") || text.contains("züm") || text.contains("zum") { return .brampton }
        if text.contains("via rail") || text == "via" {
            return .viaRail
        }
        if text.contains("go transit") || text == "go" || text.hasPrefix("go ") {
            return .goTransit
        }
        return nil
    }

    /// Legacy string lookup — prefer `carrier(matching:)` + `CarrierLogoView`.
    static func assetName(matching raw: String) -> String? {
        switch carrier(matching: raw) {
        case .goTransit: return goTransitLight
        case .viaRail: return viaRail
        case .upExpress: return upExpress
        case .miWay: return "MiWay"
        case .ttc: return "TTC"
        case .yrt: return "YRT"
        case .durham: return "DurhamTransit"
        case .oakville: return "OakvilleTransit"
        case .brampton: return "BramptonTransit"
        case .none: return nil
        }
    }
}

/// Renders a carrier logo with appearance-aware GO and UP Express marks.
struct CarrierLogoView: View {
    let carrier: BrandLogoAsset.Carrier
    var height: CGFloat = 16
    var tint: Color = ShellTheme.primaryText

    var body: some View {
        switch carrier {
        case .goTransit:
            GOTransitLogoImage(height: height)
        case .viaRail:
            BrandLogoImage(assetName: BrandLogoAsset.viaRail, height: height)
                .accessibilityLabel("VIA Rail")
        case .upExpress:
            ShellUPExpressLogo(height: height, tint: tint)
        case .miWay:
            BrandLogoImage(assetName: "MiWay", height: height)
        case .ttc:
            BrandLogoImage(assetName: "TTC", height: height)
        case .yrt:
            BrandLogoImage(assetName: "YRT", height: height)
        case .durham:
            BrandLogoImage(assetName: "DurhamTransit", height: height)
        case .oakville:
            BrandLogoImage(assetName: "OakvilleTransit", height: height)
        case .brampton:
            // Wide wordmark: a touch taller so "Brampton" stays legible.
            BrandLogoImage(assetName: "BramptonTransit", height: height * 1.4)
                .accessibilityLabel("Brampton Transit Züm")
        }
    }
}
