//
//  ShellHaptics.swift
//

import UIKit

enum ShellHaptics {
    static func lightImpact() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }
}
