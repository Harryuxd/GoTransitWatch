//
//  ShellTripDetailPerfExperiment.swift
//  Go Transit-Tracker
//
//  Temporary switches to isolate trip-detail open cost (sheet vs content vs network).
//

import Foundation

enum ShellTripDetailPerfExperiment {
    /// When `true`, stacked trip-detail sheet is empty (same detents/chrome, no API/UI).
    static let blankSheet = false
}
