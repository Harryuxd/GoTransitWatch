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
    private static let lastSelectedIconKey = "AppIcon_LastUserSelectedIcon"
    private static let seasonalOfferCountKeyPrefix = "AppIcon_SeasonalOfferCount."
    /// The seasonal-icon banner is shown at most this many times per season.
    static let maxSeasonalOffersPerSeason = 2

    enum AppIconOption: String, CaseIterable, Identifiable {
        case primary = "Default"
        case fall = "AppIcon-Fall"
        case winter = "AppIcon-Winter"
        case spring = "AppIcon-Spring"

        var id: String { rawValue }

        var displayName: String {
            switch self {
            case .primary: return String(localized: "Default")
            case .fall: return String(localized: "Fall")
            case .winter: return String(localized: "Winter")
            case .spring: return String(localized: "Spring")
            }
        }

        var seasonName: String {
            switch self {
            case .primary: return String(localized: "Summer")
            case .fall: return String(localized: "Fall")
            case .winter: return String(localized: "Winter")
            case .spring: return String(localized: "Spring")
            }
        }

        var seasonMonthsDescription: String {
            let currentYear = Calendar.current.component(.year, from: Date())
            switch self {
            case .primary:
                return currentYear <= 2026 ? String(localized: "Jun – Sep (Summer)") : String(localized: "Jun – Aug (Summer)")
            case .fall:
                return currentYear <= 2026 ? String(localized: "Oct – Nov (Fall)") : String(localized: "Sep – Nov (Fall)")
            case .winter:
                return String(localized: "Dec – Mar (Winter)")
            case .spring:
                return String(localized: "Apr – May (Spring)")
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

    /// iOS's own icon-change confirmation is unskippable and always says "**You**
    /// have changed the icon…" — wrong for a seasonal swap nobody actually tapped.
    /// So we never call `setAlternateIconName` on the rider's behalf: this banner
    /// *offers* the seasonal icon and only applies it (making that system wording
    /// literally accurate) once the rider taps to accept.
    struct SeasonalIconAnnouncement: Equatable, Identifiable {
        let id = UUID()
        let message: String
    }

    @Published private(set) var currentIcon: AppIconOption = .primary
    @Published private(set) var isAutoSeasonalEnabled: Bool
    @Published private(set) var seasonalChangeAnnouncement: SeasonalIconAnnouncement?
    /// The seasonal icon offered by `seasonalChangeAnnouncement`, applied only if
    /// the rider taps the banner to accept it.
    @Published private(set) var pendingSeasonalIcon: AppIconOption?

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
            UserDefaults.standard.set(match.rawValue, forKey: Self.lastSelectedIconKey)
        } else {
            currentIcon = .primary
            UserDefaults.standard.set(AppIconOption.primary.rawValue, forKey: Self.lastSelectedIconKey)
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

        // Home screen updates before this callback; keep in-app previews (notification mock,
        // Settings subtitle, selection radio) in sync immediately.
        currentIcon = option

        UIApplication.shared.setAlternateIconName(option.alternateIconName) { error in
            Task { @MainActor in
                if let error {
                    print("[AppIconManager] Failed to set alternate icon: \(error.localizedDescription)")
                } else {
                    UserDefaults.standard.set(option.rawValue, forKey: Self.lastSelectedIconKey)
                }
                AppIconManager.shared.refreshCurrentIcon()
            }
        }
    }

    /// Checks if the season changed while auto-seasonal is active, and — if so —
    /// *offers* the new icon rather than applying it outright. iOS's confirmation
    /// alert always claims "**You** have changed the icon…", so we only ever call
    /// `setAlternateIconName` after the rider actually taps to accept.
    func checkAndApplySeasonalIconIfNeeded() {
        guard isAutoSeasonalEnabled else { return }
        guard UIApplication.shared.supportsAlternateIcons else { return }
        let target = Self.seasonalIcon()
        guard currentIcon != target, pendingSeasonalIcon != target else { return }
        let countKey = Self.seasonalOfferCountKeyPrefix + Self.seasonID(for: target)
        let shownCount = UserDefaults.standard.integer(forKey: countKey)
        guard shownCount < Self.maxSeasonalOffersPerSeason else { return }
        UserDefaults.standard.set(shownCount + 1, forKey: countKey)
        pendingSeasonalIcon = target
        seasonalChangeAnnouncement = SeasonalIconAnnouncement(message: Self.warmSeasonalChangeMessage(for: target))
    }

    /// "fall-2026"; winter (Dec–Mar) counts as one season that spans the new year.
    static func seasonID(for icon: AppIconOption, date: Date = Date(), calendar: Calendar = .current) -> String {
        let year = calendar.component(.year, from: date)
        let month = calendar.component(.month, from: date)
        let seasonYear = icon == .winter && month <= 3 ? year - 1 : year
        return "\(icon.rawValue)-\(seasonYear)"
    }

    /// Rider tapped the seasonal-icon banner — apply the offered icon now.
    func confirmPendingSeasonalIcon() {
        guard let target = pendingSeasonalIcon else { return }
        pendingSeasonalIcon = nil
        seasonalChangeAnnouncement = nil
        selectIcon(target, disableAutoSeasonal: false)
    }

    /// Rider dismissed (or ignored) the banner — leave the icon as-is. We'll offer it
    /// again on a later launch this season, up to `maxSeasonalOffersPerSeason` times.
    func dismissSeasonalChangeAnnouncement() {
        pendingSeasonalIcon = nil
        seasonalChangeAnnouncement = nil
    }

    /// Our own warm framing, phrased as an offer the rider taps to accept — not
    /// something already done — so iOS's "You have changed the icon…" that
    /// follows is actually true.
    private static func warmSeasonalChangeMessage(for option: AppIconOption) -> String {
        switch option {
        case .fall:    return String(localized: "🍁 It's fall! Switch to our cozy Fall icon?", comment: "Toast offering a seasonal app icon.")
        case .winter:  return String(localized: "❄️ Winter's here! Switch to our Winter icon?", comment: "Toast offering a seasonal app icon.")
        case .spring:  return String(localized: "🌸 Spring has sprung! Switch to our Spring icon?", comment: "Toast offering a seasonal app icon.")
        case .primary: return String(localized: "☀️ Summer's here! Switch back to our classic icon?", comment: "Toast offering a seasonal app icon.")
        }
    }
}
