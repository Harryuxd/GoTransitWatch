//
//  AppIconManager.swift
//  Go Transit-Tracker
//
//  Manages primary, seasonal, and alternate app icon switching via UIApplication.
//

import UIKit
import SwiftUI
import Combine

@MainActor
final class AppIconManager: ObservableObject {
    static let shared = AppIconManager()

    private static let autoSeasonalKey = "AppIcon_IsAutoSeasonalEnabled"

    enum AppIconOption: String, CaseIterable, Identifiable {
        case primary = "Default"
        case fall = "AppIcon-Fall"
        case winter = "AppIcon-Winter"
        case spring = "AppIcon-Spring"

        var id: String { rawValue }

        var displayName: String {
            switch self {
            case .primary: return "Default"
            case .fall: return "Fall"
            case .winter: return "Winter"
            case .spring: return "Spring"
            }
        }

        var seasonName: String {
            switch self {
            case .primary: return "Summer"
            case .fall: return "Fall"
            case .winter: return "Winter"
            case .spring: return "Spring"
            }
        }

        var seasonMonthsDescription: String {
            let currentYear = Calendar.current.component(.year, from: Date())
            switch self {
            case .primary:
                return currentYear <= 2026 ? "Jun – Sep (Summer)" : "Jun – Aug (Summer)"
            case .fall:
                return currentYear <= 2026 ? "Oct – Nov (Fall)" : "Sep – Nov (Fall)"
            case .winter:
                return "Dec – Mar (Winter)"
            case .spring:
                return "Apr – May (Spring)"
            }
        }

        var previewAssetName: String {
            switch self {
            case .primary: return "AppIconPreview-Default"
            case .fall: return "AppIconPreview-Fall"
            case .winter: return "AppIconPreview-Winter"
            case .spring: return "AppIconPreview-Spring"
            }
        }

        /// The string name passed to `UIApplication.shared.setAlternateIconName`.
        /// Nil resets to the primary default app icon.
        var alternateIconName: String? {
            switch self {
            case .primary: return nil
            case .fall: return "AppIcon-Fall"
            case .winter: return "AppIcon-Winter"
            case .spring: return "AppIcon-Spring"
            }
        }
    }

    /// Warm, in-app heads-up shown right before iOS's own (unskippable, flatly-worded)
    /// "You have changed the icon for ..." confirmation — so an *automatic* seasonal
    /// swap reads as an intentional, friendly touch instead of a jarring surprise.
    struct SeasonalIconAnnouncement: Equatable, Identifiable {
        let id = UUID()
        let message: String
    }

    @Published private(set) var currentIcon: AppIconOption = .primary
    @Published private(set) var isAutoSeasonalEnabled: Bool
    @Published private(set) var seasonalChangeAnnouncement: SeasonalIconAnnouncement?

    init() {
        if let stored = UserDefaults.standard.object(forKey: Self.autoSeasonalKey) as? Bool {
            self.isAutoSeasonalEnabled = stored
        } else {
            self.isAutoSeasonalEnabled = true
        }
        refreshCurrentIcon()
    }

    static func seasonalIcon(for date: Date = Date(), calendar: Calendar = .current) -> AppIconOption {
        let year = calendar.component(.year, from: date)
        let month = calendar.component(.month, from: date)

        switch month {
        case 12, 1, 2, 3:
            // Winter runs through March
            return .winter
        case 4, 5:
            // Spring runs April through May
            return .spring
        case 6, 7, 8:
            // Summer
            return .primary
        case 9:
            // For 2026 only, Fall starts in October so September remains Default (Summer).
            // In 2027 and later, Fall starts in September.
            return (year <= 2026) ? .primary : .fall
        case 10, 11:
            // Fall
            return .fall
        default:
            return .primary
        }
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

    func setAutoSeasonalEnabled(_ enabled: Bool) {
        guard isAutoSeasonalEnabled != enabled else { return }
        isAutoSeasonalEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: Self.autoSeasonalKey)

        if enabled {
            let target = Self.seasonalIcon()
            if currentIcon != target {
                selectIcon(target, disableAutoSeasonal: false)
            }
        }
    }

    func selectIcon(_ option: AppIconOption, disableAutoSeasonal: Bool = true) {
        if disableAutoSeasonal {
            isAutoSeasonalEnabled = false
            UserDefaults.standard.set(false, forKey: Self.autoSeasonalKey)
        }

        guard UIApplication.shared.supportsAlternateIcons else { return }
        guard option != currentIcon else { return }

        UIApplication.shared.setAlternateIconName(option.alternateIconName) { error in
            Task { @MainActor in
                if let error {
                    print("[AppIconManager] Failed to set alternate icon: \(error.localizedDescription)")
                }
                AppIconManager.shared.refreshCurrentIcon()
            }
        }
    }

    /// Checks if the season changed while auto-seasonal is active, and applies the new icon if needed.
    func checkAndApplySeasonalIconIfNeeded() {
        guard isAutoSeasonalEnabled else { return }
        guard UIApplication.shared.supportsAlternateIcons else { return }
        let target = Self.seasonalIcon()
        if currentIcon != target {
            seasonalChangeAnnouncement = SeasonalIconAnnouncement(message: Self.warmSeasonalChangeMessage(for: target))
            selectIcon(target, disableAutoSeasonal: false)
        }
    }

    func dismissSeasonalChangeAnnouncement() {
        seasonalChangeAnnouncement = nil
    }

    /// Our own warm framing for an *automatic* seasonal icon swap. iOS's system
    /// confirmation ("You have changed the icon for …") can't be reworded or
    /// suppressed, so this appears first to give the change friendly context.
    private static func warmSeasonalChangeMessage(for option: AppIconOption) -> String {
        switch option {
        case .fall:    return "🍁 It's fall! We've switched to our cozy Fall icon."
        case .winter:  return "❄️ Winter's here — enjoy our new Winter icon."
        case .spring:  return "🌸 Spring has sprung! Here's our fresh Spring icon."
        case .primary: return "☀️ Summer's here! We're back to our classic icon."
        }
    }
}
