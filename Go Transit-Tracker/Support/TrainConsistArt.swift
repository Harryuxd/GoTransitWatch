//
//  TrainConsistArt.swift
//  Go Transit-Tracker
//
//  Maps Metrolinx ServiceataGlance `Cars` values to the bundled coach assets
//  (Train — 6 cars, Train — 10 cars, Train — 12 cars). Unknown counts snap to the nearest asset.
//

import Foundation

enum TrainConsistArt {
    /// Asset catalog names we ship for GO consist lengths.
    static let knownCounts = [6, 10, 12]

    /// Parses API `Cars` (e.g. "12", "6") into an integer coach count.
    static func parseCars(_ raw: String?) -> Int? {
        guard let raw else { return nil }
        let digits = raw.filter(\.isNumber)
        guard !digits.isEmpty, let value = Int(digits), value > 0 else { return nil }
        return value
    }

    /// Catalog image name for a coach count — exact match or nearest of 6 / 10 / 12.
    static func assetName(for cars: Int) -> String {
        let nearest = knownCounts.min(by: { abs($0 - cars) < abs($1 - cars) }) ?? 12
        return "Train — \(nearest) cars"
    }

    /// Human-readable label using the snapped asset count (matches what we draw).
    static func displayCount(for cars: Int) -> Int {
        knownCounts.min(by: { abs($0 - cars) < abs($1 - cars) }) ?? 12
    }
}
