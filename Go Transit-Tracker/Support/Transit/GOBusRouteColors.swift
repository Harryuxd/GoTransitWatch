//
//  GOBusRouteColors.swift
//  Go Transit-Tracker
//
//  GO Transit's officially assigned bus route colours from the GO GTFS feed
//  (`routes.txt` `route_color`). Badges share the corridor colour and choose
//  their logo and number ink for contrast.
//

import SwiftUI

enum GOBusRouteColor {
    private static let orange = "F57F25"
    private static let alternateOrange = "F78025"

    /// Route short name → fill hex from GO GTFS `route_color`.
    private static let palette: [String: String] = [
        // Lakeshore West garnet
        "11": "98002E",
        "12": "98002E",
        "15": "98002E",
        "16": "98002E",
        "18": "98002E",
        // Milton / Hwy 407 West orange
        "17": alternateOrange,
        "19": orange,
        "21": orange,
        "22": alternateOrange,
        "25": orange,
        "27": orange,
        // Kitchener green
        "29": "00853E",
        "30": "00853E",
        "31": "00853E",
        "32": "00853E",
        "33": "00853E",
        "36": "00853E",
        "37": "00853E",
        "38": "00853E",
        // Union Pearson Express
        "35": "00A6FF",
        // Hwy 407 cross-regional purple
        "40": "A11984",
        "41": "A21984",
        "43": "A21884",
        "47": "A21984",
        "48": "A21884",
        "94": "A21884",
        // Hwy 407 East purple
        "52": "6F298D",
        "56": "6F298D",
        // Richmond Hill blue
        "61": "0099C7",
        // Barrie navy
        "65": "003767",
        "67": "003767",
        "68": "003767",
        // Stouffville brown
        "70": "794500",
        "71": "794500",
        // Lakeshore East red
        "88": "FF0D00",
        "90": "FF0D00",
        "92": "FF0D00",
        "96": "FF0D00",
    ]

    private static let fallbackFill = "00853E"

    static func fillHex(for code: String) -> String {
        let key = code.trimmingCharacters(in: .whitespaces).uppercased()
        if let exact = palette[key] { return exact }
        let base = key.prefix { $0.isNumber }
        if !base.isEmpty, let match = palette[String(base)] { return match }
        return fallbackFill
    }

    static func usesOrangeFill(for code: String) -> Bool {
        let hex = fillHex(for: code)
        return hex == orange || hex == alternateOrange
    }

    /// GO's assigned flat fill colour for a bus route.
    static func fill(for code: String) -> Color { Color(hex: fillHex(for: code)) }
}
