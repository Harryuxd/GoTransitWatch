import Foundation
import Combine

//
//  PromoCodeManager.swift
//  Go Transit-Tracker
//
//  Manages promotional unlock codes:
//  - Station Names (e.g. UNION, OAKVILLE, CLARKSON): 6 Months Free Pro (+180 days)
//  - Train Line Names (e.g. LAKESHORE WEST, KITCHENER, BARRIE): 1 Year Free Pro (+365 days)
//  - VIP / Friends Codes (e.g. HARRYVIP, FOUNDER, TRANSITFRIENDS): 2 Years Free Pro (+730 days)
//

@MainActor
final class PromoCodeManager: ObservableObject {
    static let shared = PromoCodeManager()

    private enum Keys {
        static let activePromoCode = "promo.activeCode.v1"
        static let promoGrantedDays = "promo.grantedDays.v1"
        static let promoActivatedAt = "promo.activatedAt.v1"
        static let promoExpiresAt = "promo.expiresAt.v2"
        static let redeemedHistory = "promo.redeemedHistory.v1"
    }

    @Published private(set) var activeCode: String?
    @Published private(set) var promoExpiresAt: Date?
    @Published private(set) var isPromoActive: Bool = false

    private let defaults: UserDefaults

    init(defaults: UserDefaults = SharedDefaults.userDefaults()) {
        self.defaults = defaults
        refreshState()
    }

    func refreshState(now: Date = Date()) {
        guard let code = defaults.string(forKey: Keys.activePromoCode),
              let activatedAt = defaults.object(forKey: Keys.promoActivatedAt) as? Date else {
            activeCode = nil
            promoExpiresAt = nil
            isPromoActive = false
            return
        }

        let days = defaults.integer(forKey: Keys.promoGrantedDays)
        // Older grants used fixed day counts. New grants use calendar months/years.
        let expirationDate = defaults.object(forKey: Keys.promoExpiresAt) as? Date
            ?? activatedAt.addingTimeInterval(TimeInterval(days * 86_400))

        if now < expirationDate {
            activeCode = code
            promoExpiresAt = expirationDate
            isPromoActive = true
        } else {
            activeCode = nil
            promoExpiresAt = nil
            isPromoActive = false
        }
    }

    enum RedemptionResult {
        case success(days: Int, description: String)
        case alreadyUsed
        case invalidCode
    }

    /// Evaluates and applies a promo code string.
    func redeem(code: String, now: Date = Date(), gracePeriodEnd: Date? = nil) -> RedemptionResult {
        let normalized = code
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()

        guard !normalized.isEmpty else { return .invalidCode }

        var redeemedHistory = defaults.stringArray(forKey: Keys.redeemedHistory) ?? []
        if redeemedHistory.contains(normalized) {
            return .alreadyUsed
        }

        if let days = durationInDays(for: normalized) {
            let description: String
            switch days {
            case 180:
                description = "6 Months Free GO Train Watch Pro"
            case 365:
                description = "1 Year Free GO Train Watch Pro (Line Giveaway)"
            case 730:
                description = "2 Years Free GO Train Watch Pro (VIP Access)"
            default:
                description = "\(days) Days Free GO Train Watch Pro"
            }

            // Preserve the remaining introductory month and any unexpired promo.
            // Access stays continuous; the newly granted days begin after that window.
            refreshState(now: now)
            let introEnd = gracePeriodEnd ?? EntitlementManager.shared.gracePeriodEndDate
            let startsAt = max(now, max(introEnd, promoExpiresAt ?? .distantPast))
            let component: Calendar.Component = days == 180 ? .month : .year
            let value = days == 180 ? 6 : (days == 365 ? 1 : 2)
            let expiresAt = Calendar.current.date(byAdding: component, value: value, to: startsAt)
                ?? startsAt.addingTimeInterval(TimeInterval(days * 86_400))
            defaults.set(normalized, forKey: Keys.activePromoCode)
            defaults.set(days, forKey: Keys.promoGrantedDays)
            defaults.set(startsAt, forKey: Keys.promoActivatedAt)
            defaults.set(expiresAt, forKey: Keys.promoExpiresAt)

            redeemedHistory.append(normalized)
            defaults.set(redeemedHistory, forKey: Keys.redeemedHistory)

            refreshState(now: now)
            Task {
                await EntitlementManager.shared.refreshEntitlements()
            }
            return .success(days: days, description: description)
        }

        return .invalidCode
    }

    /// Maps code to granted access duration
    private func durationInDays(for normalized: String) -> Int? {
        // 1. VIP / Friends Codes (2 Years = 730 Days)
        let vipCodes: Set<String> = [
            "67INTHEHOUSE",
            "HARRYVIP",
            "FOUNDER",
            "FRIEND",
            "FRIENDS",
            "TRANSITFRIENDS",
            "CREW",
            "INSIDER",
            "VIP2026",
            "SPECIALGUEST"
        ]
        if vipCodes.contains(normalized) {
            return 730
        }

        // 2. Train Line Names (1 Year = 365 Days)
        // Checks full line names and line codes
        let lineNamesToDuration: [String: Int] = [
            "LAKESHORE WEST": 365,
            "LAKESHORE EAST": 365,
            "LAKESHORE": 365,
            "KITCHENER": 365,
            "BARRIE": 365,
            "MILTON": 365,
            "STOUFFVILLE": 365,
            "RICHMOND HILL": 365,
            "UP EXPRESS": 365,
            "UPEXPRESS": 365,
            // Short codes
            "LW": 365,
            "LE": 365,
            "KI": 365,
            "BR": 365,
            "MI": 365,
            "ST": 365,
            "RH": 365,
            "UP": 365
        ]
        if let days = lineNamesToDuration[normalized] {
            return days
        }

        // 3. Station Names (6 Months = 180 Days)
        // Check bundled rail stations
        let isRailStation = GOStation.bundled.contains { station in
            let stationName = station.name
                .uppercased()
                .replacingOccurrences(of: " GO", with: "")
                .replacingOccurrences(of: " STATION", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let stopCode = station.stopCode.uppercased()

            return normalized == stationName ||
                   normalized == "\(stationName)GO" ||
                   normalized == stopCode
        }

        if isRailStation {
            return 180
        }

        // Also accept common GO stations directly
        let commonStations: Set<String> = [
            "UNION", "OAKVILLE", "CLARKSON", "PORT CREDIT", "LONG BRANCH", "MIMICO", "EXHIBITION",
            "BRONTE", "APPLEBY", "BURLINGTON", "ALDERSHOT", "HAMILTON", "WEST HARBOUR",
            "DANFORTH", "SCARBOROUGH", "EGLINTON", "GUILDWOOD", "ROUGE HILL", "PICKERING", "AJAX", "WHITBY", "OSHAWA",
            "BLOOR", "WESTON", "ETOBICOKE NORTH", "MALTON", "BRAMALEA", "BRAMPTON", "MOUNT PLEASANT", "GEORGETOWN", "ACTON", "GUELPH", "KITCHENER",
            "DOWNSVIEW PARK", "RUTHERFORD", "MAPLE", "KING CITY", "AURORA", "NEWMARKET", "EAST GWILLIMBURY", "BRADFORD", "BARRIE SOUTH", "ALLANDALE",
            "ORIENTED", "OLD CUMMER", "GORMLEY", "BLOOMINGTON", "KENNEDY", "AGINCOURT", "MILLIKEN", "UNIONVILLE", "CENTENNIAL", "MARKHAM", "MOUNT JOY", "STOUFFVILLE", "OLD ELM",
            "KIPLING", "DIXIE", "COOKSVILLE", "ERINDALE", "STREETSVILLE", "MEADOWVALE", "LISGAR"
        ]

        if commonStations.contains(normalized) {
            return 180
        }

        return nil
    }
}
