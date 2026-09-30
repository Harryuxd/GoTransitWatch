//
//  GOBusRouteColors.swift
//  Go Transit-Tracker
//
//  GO Transit's officially assigned bus route colours from the GO GTFS feed
//  (`routes.txt` `route_color`). Buses inherit their corridor colour. Badges use
//  a flat fill with white icon + number for contrast (Add Route / list chips).
//

import SwiftUI

enum GOBusRouteColor {
    /// Route short name → fill hex from GO GTFS `route_color`.
    private static let palette: [String: String] = [
        // Lakeshore West garnet
        "11": "98002E",
        "12": "98002E",
        "15": "98002E",
        "16": "98002E",
        "18": "98002E",
        // Milton / Hwy 407 West orange
        "17": "F78025",
        "19": "F57F25",
        "21": "F57F25",
        "22": "F78025",
        "25": "F57F25",
        "27": "F57F25",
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

    /// GO's assigned flat fill colour for a bus route.
    static func fill(for code: String) -> Color { Color(hex: fillHex(for: code)) }
}
