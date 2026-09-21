//
//  AppIconManager.swift
//  Go Transit-Tracker
//
//  Manages primary and alternate app icon switching via UIApplication.
//

import UIKit
import SwiftUI
import Combine

@MainActor
final class AppIconManager: ObservableObject {
    static let shared = AppIconManager()

    enum AppIconOption: String, CaseIterable, Identifiable {
        case primary = "Default"
        case fall = "AppIcon-Fall"

        var id: String { rawValue }

        var displayName: String {
            switch self {
            case .primary: return "Default"
            case .fall: return "Fall"
            }
        }

        var previewAssetName: String {
            switch self {
            case .primary: return "AppIconPreview-Default"
            case .fall: return "AppIconPreview-Fall"
            }
        }

        /// The string name passed to `UIApplication.shared.setAlternateIconName`.
        /// Nil resets to the primary default app icon.
        var alternateIconName: String? {
            switch self {
            case .primary: return nil
            case .fall: return "AppIcon-Fall"
            }
        }
    }

    @Published private(set) var currentIcon: AppIconOption = .primary

    init() {
        refreshCurrentIcon()
    }

    func refreshCurrentIcon() {
        guard UIApplication.shared.supportsAlternateIcons else {
            currentIcon = .primary
            return
        }
        let alternateName = UIApplication.shared.alternateIconName
        if let alternateName, let match = AppIconOption.allCases.first(where: { $0.alternateIconName == alternateName }) {
            currentIcon = match
        } else {
            currentIcon = .primary
        }
    }

    func selectIcon(_ option: AppIconOption) {
        guard UIApplication.shared.supportsAlternateIcons else { return }
        guard option != currentIcon else { return }

        UIApplication.shared.setAlternateIconName(option.alternateIconName) { [weak self] error in
            Task { @MainActor in
                if let error {
                    print("[AppIconManager] Failed to set alternate icon: \(error.localizedDescription)")
                }
                self?.refreshCurrentIcon()
            }
        }
    }
}
