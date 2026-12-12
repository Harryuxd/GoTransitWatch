import Foundation
import ActivityKit
import CoreGraphics
import SwiftUI

//
//  TripReminderModels.swift
//  Shared reminder + Live Activity contracts for leave reminders and in-trip tracking.
//  ContentState carries ordered stopCodes + lastPassedIndex for the horizontal stop spine.
//

struct TripReminderPayload: Codable, Hashable, Identifiable {
    let id: String
    let routeLabel: String
    let fromCode: String
    let toCode: String
    let fromName: String
    let toName: String
    let departureDate: Date
    let arrivalDate: Date
    let lineName: String
    let lineCode: String?
    let tripNumber: String?
    let platformText: String?
    let statusLabel: String
    let statusDetail: String?
    let mode: String
    /// Ordered stop codes from origin → destination when known (Live Activity spine).
    let stopCodes: [String]?
    let isExpress: Bool
    /// Where this train ends (e.g. Mount Pleasant on a short-turn), so saved rows can show
    /// "Train ends at …" like search results. Nil for older saves and buses.
    let terminusStopCode: String?

    enum CodingKeys: String, CodingKey {
        case id, routeLabel, fromCode, toCode, fromName, toName
        case departureDate, arrivalDate, lineName, lineCode, tripNumber
        case platformText, statusLabel, statusDetail, mode, stopCodes, isExpress, terminusStopCode
    }

    init(
        id: String,
        routeLabel: String,
        fromCode: String,
        toCode: String,
        fromName: String,
        toName: String,
        departureDate: Date,
        arrivalDate: Date,
        lineName: String,
        lineCode: String?,
        tripNumber: String?,
        platformText: String?,
        statusLabel: String,
        statusDetail: String?,
        mode: String,
        stopCodes: [String]? = nil,
        isExpress: Bool = false,
        terminusStopCode: String? = nil
    ) {
        self.id = id
        self.routeLabel = routeLabel
        self.fromCode = fromCode
        self.toCode = toCode
        self.fromName = fromName
        self.toName = toName
        self.departureDate = departureDate
        self.arrivalDate = TransitDateParser.sanitizeArrivalDate(departureDate: departureDate, arrivalDate: arrivalDate)
        self.lineName = lineName
        self.lineCode = lineCode
        self.tripNumber = tripNumber
        self.platformText = platformText
        self.statusLabel = statusLabel
        self.statusDetail = statusDetail
        self.mode = mode
        self.stopCodes = stopCodes
        self.isExpress = isExpress
        self.terminusStopCode = terminusStopCode
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        routeLabel = try container.decode(String.self, forKey: .routeLabel)
        fromCode = try container.decode(String.self, forKey: .fromCode)
        toCode = try container.decode(String.self, forKey: .toCode)
        fromName = try container.decode(String.self, forKey: .fromName)
        toName = try container.decode(String.self, forKey: .toName)
        departureDate = try container.decode(Date.self, forKey: .departureDate)
        let rawArrival = try container.decodeIfPresent(Date.self, forKey: .arrivalDate)
            ?? departureDate.addingTimeInterval(45 * 60)
        arrivalDate = TransitDateParser.sanitizeArrivalDate(departureDate: departureDate, arrivalDate: rawArrival)
        lineName = try container.decode(String.self, forKey: .lineName)
        lineCode = try container.decodeIfPresent(String.self, forKey: .lineCode)
        tripNumber = try container.decodeIfPresent(String.self, forKey: .tripNumber)
        platformText = try container.decodeIfPresent(String.self, forKey: .platformText)
        statusLabel = try container.decode(String.self, forKey: .statusLabel)
        statusDetail = try container.decodeIfPresent(String.self, forKey: .statusDetail)
        mode = try container.decode(String.self, forKey: .mode)
        stopCodes = try container.decodeIfPresent([String].self, forKey: .stopCodes)
        isExpress = try container.decodeIfPresent(Bool.self, forKey: .isExpress) ?? false
        terminusStopCode = try container.decodeIfPresent(String.self, forKey: .terminusStopCode)
    }

    /// Stop list for Live Activity seeding — timeline codes, or from/to fallback.
    var resolvedStopCodes: [String] {
        if let stopCodes, stopCodes.count >= 2 {
            return stopCodes
        }
        return [fromCode, toCode]
    }

    var departureSummary: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_CA_POSIX")
        formatter.dateStyle = .none
        formatter.timeStyle = .short
        return formatter.string(from: departureDate)
    }

    var notesText: String {
        var lines: [String] = [
            routeLabel,
            String(localized: "Departure: \(departureSummary)", comment: "Calendar note line showing the departure time"),
            String(localized: "Line: \(lineName)", comment: "Calendar note line showing the GO line name. Do not translate the line name itself.")
        ]

        if let tripNumber, !tripNumber.isEmpty {
            lines.append(String(localized: "Trip: \(tripNumber)", comment: "Calendar note line showing the trip number"))
        }
        if let platformText, !platformText.isEmpty {
            lines.append(platformText)
        }

        let statusText: String
        if let statusDetail, !statusDetail.isEmpty {
            statusText = "\(statusLabel) \(statusDetail)"
        } else {
            statusText = statusLabel
        }
        lines.append(String(localized: "Status: \(statusText)", comment: "Calendar note line showing the trip status"))

        return lines.joined(separator: "\n")
    }
}

enum ReminderLeadTime: Hashable, Codable, Identifiable, CaseIterable {
    case fiveMinutes
    case tenMinutes
    case fifteenMinutes
    case thirtyMinutes
    case fortyFiveMinutes
    case oneHour
    case custom(Int)

    var id: String {
        switch self {
        case .fiveMinutes: return "5"
        case .tenMinutes: return "10"
        case .fifteenMinutes: return "15"
        case .thirtyMinutes: return "30"
        case .fortyFiveMinutes: return "45"
        case .oneHour: return "60"
        case .custom(let minutes): return "custom-\(minutes)"
        }
    }

    static var allCases: [ReminderLeadTime] {
        [.fiveMinutes, .tenMinutes, .fifteenMinutes, .thirtyMinutes, .fortyFiveMinutes, .oneHour]
    }

    var minutes: Int {
        switch self {
        case .fiveMinutes: return 5
        case .tenMinutes: return 10
        case .fifteenMinutes: return 15
        case .thirtyMinutes: return 30
        case .fortyFiveMinutes: return 45
        case .oneHour: return 60
        case .custom(let minutes): return minutes
        }
    }

    var label: String {
        switch self {
        case .fiveMinutes: return String(localized: "5 minutes")
        case .tenMinutes: return String(localized: "10 minutes")
        case .fifteenMinutes: return String(localized: "15 minutes")
        case .thirtyMinutes: return String(localized: "30 minutes")
        case .fortyFiveMinutes: return String(localized: "45 minutes")
        case .oneHour: return String(localized: "1 hour")
        case .custom(let minutes): return String(localized: "\(minutes) min")
        }
    }
}

struct PendingTripReminder: Codable, Hashable, Identifiable {
    let id: String
    let payload: TripReminderPayload
    let fireDate: Date
    let leadMinutes: Int
    let createdAt: Date
    /// Legacy storage field; reminders now use notifications only. Always saved as false.
    var ownsLiveActivity: Bool
}

struct ReminderToast: Identifiable, Equatable {
    enum Style {
        case success
        case error
    }

    let id = UUID()
    let message: String
    let style: Style
}

/// Leave-soon reminder vs in-progress train tracking Live Activity.
enum TripLiveActivityKind: String, Codable, Hashable {
    case reminder
    case tracking
}

/// Locale-independent status key mirrored in `live-activity-server/lib/types.ts`.
nonisolated enum TripStatusKey: String, Codable, Hashable {
    case onTime
    case early
    case delayed
    case cancelled
    case boarding
    case departed
    case arrived
    case scheduled
    case trackingUnavailable

    init(statusLabel: String?) {
        let raw = (statusLabel ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if raw.contains("cancel") || raw == "c" { self = .cancelled }
        else if raw.contains("arrived") { self = .arrived }
        else if raw.contains("unavailable") { self = .trackingUnavailable }
        else if raw.contains("boarding") || raw == "b" { self = .boarding }
        else if raw.contains("departed") || raw == "x" { self = .departed }
        else if raw.contains("delay") || raw.contains("late") || raw == "d" { self = .delayed }
        else if raw.contains("early") || raw == "e" { self = .early }
        else if raw == "scheduled" { self = .scheduled }
        else { self = .onTime }
    }
}

/// Resolves the preferred supported locale tag (`en`, `fr-CA`, `zh-Hans`, `zh-Hant`, `pa`, `es-MX`, `hi`).
nonisolated enum AppLocaleResolver {
    static let supported: [String] = ["en", "fr-CA", "zh-Hans", "zh-Hant", "pa", "es-MX", "hi"]

    static var current: String {
        resolve(from: Locale.preferredLanguages)
    }

    static func resolve(from identifiers: [String]) -> String {
        for raw in identifiers {
            let tag = raw.replacingOccurrences(of: "_", with: "-").trimmingCharacters(in: .whitespacesAndNewlines)
            if let exact = supported.first(where: { $0.caseInsensitiveCompare(tag) == .orderedSame }) {
                return exact
            }
            let lower = tag.lowercased()
            if lower.hasPrefix("en") { return "en" }
            if lower.hasPrefix("fr") { return "fr-CA" }
            if lower.hasPrefix("zh-hant") || lower.hasPrefix("zh-hk") || lower.hasPrefix("zh-tw") || lower.hasPrefix("zh-mo") { return "zh-Hant" }
            if lower.hasPrefix("zh") { return "zh-Hans" }
            if lower.hasPrefix("pa") { return "pa" }
            if lower.hasPrefix("es") { return "es-MX" }
            if lower.hasPrefix("hi") { return "hi" }
        }
        return "en"
    }
}

/// ActivityKit reads attributes and content states outside the app's main actor.
/// When to tell a rider to be on the platform. GO's delay predictions shrink as a late train
/// makes up time, so counting down to the prediction made a rider miss trip 3860 (+3m
/// predicted, left +1.5m). Small delays count to the timetable; big ones keep a 2-min buffer.
/// Mirrors `boardByDepartureSeconds` in `live-activity-server/lib/trip-updater.ts`.
nonisolated enum DepartureBoardBy {
    static let scheduleThreshold: TimeInterval = 5 * 60
    static let buffer: TimeInterval = 2 * 60
    static let finalApproachWindow: TimeInterval = 10 * 60

    static func date(scheduled: Date, predicted: Date) -> Date {
        let delay = predicted.timeIntervalSince(scheduled)
        guard delay >= scheduleThreshold else { return min(scheduled, predicted) }
        return predicted.addingTimeInterval(-buffer)
    }
}

/// Keep this contract nonisolated even though the app target defaults to MainActor isolation.
nonisolated struct TripReminderActivityAttributes: ActivityAttributes {
    nonisolated struct ContentState: Codable, Hashable {
        let kind: TripLiveActivityKind
        let routeLabel: String
        let departureDate: Date
        let arrivalDate: Date
        let lineName: String
        let lineCode: String?
        let statusLabel: String
        let statusDetail: String?
        var statusKey: TripStatusKey?

        var resolvedStatusKey: TripStatusKey {
            statusKey ?? TripStatusKey(statusLabel: statusLabel)
        }
        /// Departure platform at the from station.
        let fromPlatformText: String?
        /// Arrival platform at the to station when known.
        let toPlatformText: String?
        /// Track/platform label per passenger stop code (canonical). Empty when unknown.
        let stopPlatforms: [String: String]
        /// From ServiceataGlance — nil when unknown.
        let isInMotion: Bool?
        let atStationCode: String?
        let atStationName: String?
        /// Glance corridor hints — kept when the feed drops so platform chips stay stable.
        let prevStopCode: String?
        let nextStopCode: String?
        /// Ordered stop codes for the horizontal Live Activity spine.
        let stopCodes: [String]
        /// Largest index in `stopCodes` that has been passed; `-1` when none.
        let lastPassedIndex: Int
        /// ServiceataGlance GPS — nil when unknown.
        let trainLatitude: Double?
        let trainLongitude: Double?
        /// Precomputed haversine distance (km) from train GPS to the boarding station.
        let trainDistanceToOriginKm: Double?
        /// When the live data behind this state was fetched (app or server clock).
        /// Lets the app avoid replacing a newer server push with an older local fetch.
        var observedAt: Date?
        /// True once GO has assigned the boarding platform (Track.Actual / ActualPlatform),
        /// false or nil while it is only the scheduled one. Sticky: never goes back to false
        /// once a confirmed platform has been shown.
        var fromPlatformConfirmed: Bool?
        /// Timetable time at each entry of `stopCodes`. Nil when unknown or misaligned;
        /// the timetable progress floor then falls back to even spacing.
        var stopTimes: [Date]?
        /// GO's predicted departure when `departureDate` is the rider's board-by time
        /// (see `DepartureBoardBy`). Departure detection must use this, not the countdown.
        var liveDepartureDate: Date?
        /// Timetable departure from the boarding stop; the stale-feed countdown falls back to it.
        var scheduledDepartureDate: Date?
        /// Opt-in: render a bus / multi-leg trip in the train split layout (dark trip board +
        /// lime "Next stop / N stops left" bar) instead of the green journey card. Optional so
        /// decoding stays backward compatible; nil/false keeps the normal bus card.
        var preferSplitBanner: Bool?

        /// When the train is actually expected to leave — for "has it gone?" checks.
        var expectedDepartureDate: Date { liveDepartureDate ?? departureDate }

        enum CodingKeys: String, CodingKey {
            case kind, routeLabel, departureDate, arrivalDate, lineName, lineCode
            case statusLabel, statusDetail, statusKey, fromPlatformText, toPlatformText, stopPlatforms
            case isInMotion, atStationCode, atStationName, prevStopCode, nextStopCode, stopCodes, lastPassedIndex
            case trainLatitude, trainLongitude, trainDistanceToOriginKm, observedAt
            case fromPlatformConfirmed, stopTimes, liveDepartureDate, scheduledDepartureDate
            case preferSplitBanner
        }

        init(
            kind: TripLiveActivityKind,
            routeLabel: String,
            departureDate: Date,
            arrivalDate: Date,
            lineName: String,
            lineCode: String?,
            statusLabel: String,
            statusDetail: String?,
            statusKey: TripStatusKey? = nil,
            fromPlatformText: String?,
            toPlatformText: String?,
            stopPlatforms: [String: String] = [:],
            isInMotion: Bool?,
            atStationCode: String?,
            atStationName: String?,
            prevStopCode: String? = nil,
            nextStopCode: String? = nil,
            stopCodes: [String] = [],
            lastPassedIndex: Int = -1,
            trainLatitude: Double? = nil,
            trainLongitude: Double? = nil,
            trainDistanceToOriginKm: Double? = nil,
            observedAt: Date? = nil
        ) {
            self.kind = kind
            self.routeLabel = routeLabel
            self.departureDate = departureDate
            self.arrivalDate = TransitDateParser.sanitizeArrivalDate(departureDate: departureDate, arrivalDate: arrivalDate)
            self.lineName = lineName
            self.lineCode = lineCode
            self.statusLabel = statusLabel
            self.statusDetail = statusDetail
            self.statusKey = statusKey ?? TripStatusKey(statusLabel: statusLabel)
            self.fromPlatformText = fromPlatformText
            self.toPlatformText = toPlatformText
            self.stopPlatforms = stopPlatforms
            self.isInMotion = isInMotion
            self.atStationCode = atStationCode
            self.atStationName = atStationName
            self.prevStopCode = prevStopCode
            self.nextStopCode = nextStopCode
            self.stopCodes = stopCodes
            self.lastPassedIndex = lastPassedIndex
            self.trainLatitude = trainLatitude
            self.trainLongitude = trainLongitude
            self.trainDistanceToOriginKm = trainDistanceToOriginKm
            self.observedAt = observedAt
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            kind = try container.decode(TripLiveActivityKind.self, forKey: .kind)
            routeLabel = try container.decode(String.self, forKey: .routeLabel)
            departureDate = try container.decode(Date.self, forKey: .departureDate)
            let rawArrival = try container.decode(Date.self, forKey: .arrivalDate)
            arrivalDate = TransitDateParser.sanitizeArrivalDate(departureDate: departureDate, arrivalDate: rawArrival)
            lineName = try container.decode(String.self, forKey: .lineName)
            lineCode = try container.decodeIfPresent(String.self, forKey: .lineCode)
            statusLabel = try container.decode(String.self, forKey: .statusLabel)
            statusDetail = try container.decodeIfPresent(String.self, forKey: .statusDetail)
            statusKey = try container.decodeIfPresent(TripStatusKey.self, forKey: .statusKey) ?? TripStatusKey(statusLabel: statusLabel)
            fromPlatformText = try container.decodeIfPresent(String.self, forKey: .fromPlatformText)
            toPlatformText = try container.decodeIfPresent(String.self, forKey: .toPlatformText)
            stopPlatforms = try container.decodeIfPresent([String: String].self, forKey: .stopPlatforms) ?? [:]
            isInMotion = try container.decodeIfPresent(Bool.self, forKey: .isInMotion)
            atStationCode = try container.decodeIfPresent(String.self, forKey: .atStationCode)
            atStationName = try container.decodeIfPresent(String.self, forKey: .atStationName)
            prevStopCode = try container.decodeIfPresent(String.self, forKey: .prevStopCode)
            nextStopCode = try container.decodeIfPresent(String.self, forKey: .nextStopCode)
            stopCodes = try container.decodeIfPresent([String].self, forKey: .stopCodes) ?? []
            lastPassedIndex = try container.decodeIfPresent(Int.self, forKey: .lastPassedIndex) ?? -1
            trainLatitude = try container.decodeIfPresent(Double.self, forKey: .trainLatitude)
            trainLongitude = try container.decodeIfPresent(Double.self, forKey: .trainLongitude)
            trainDistanceToOriginKm = try container.decodeIfPresent(Double.self, forKey: .trainDistanceToOriginKm)
            observedAt = try container.decodeIfPresent(Date.self, forKey: .observedAt)
            fromPlatformConfirmed = try container.decodeIfPresent(Bool.self, forKey: .fromPlatformConfirmed)
            let times = try? container.decodeIfPresent([Date].self, forKey: .stopTimes)
            stopTimes = times.flatMap { $0.count == stopCodes.count ? $0 : nil }
            liveDepartureDate = try container.decodeIfPresent(Date.self, forKey: .liveDepartureDate)
            scheduledDepartureDate = try container.decodeIfPresent(Date.self, forKey: .scheduledDepartureDate)
            preferSplitBanner = try container.decodeIfPresent(Bool.self, forKey: .preferSplitBanner)
        }

        static func reminder(
            routeLabel: String,
            departureDate: Date,
            arrivalDate: Date,
            lineName: String,
            lineCode: String?,
            statusLabel: String,
            statusDetail: String?,
            statusKey: TripStatusKey? = nil,
            fromPlatformText: String?,
            toPlatformText: String? = nil,
            stopPlatforms: [String: String] = [:],
            stopCodes: [String] = [],
            lastPassedIndex: Int = -1
        ) -> ContentState {
            ContentState(
                kind: .reminder,
                routeLabel: routeLabel,
                departureDate: departureDate,
                arrivalDate: arrivalDate,
                lineName: lineName,
                lineCode: lineCode,
                statusLabel: statusLabel,
                statusDetail: statusDetail,
                fromPlatformText: fromPlatformText,
                toPlatformText: toPlatformText,
                stopPlatforms: stopPlatforms,
                isInMotion: nil,
                atStationCode: nil,
                atStationName: nil,
                stopCodes: stopCodes,
                lastPassedIndex: lastPassedIndex
            )
        }

        static func tracking(
            routeLabel: String,
            departureDate: Date,
            arrivalDate: Date,
            lineName: String,
            lineCode: String?,
            statusLabel: String,
            statusDetail: String?,
            statusKey: TripStatusKey? = nil,
            fromPlatformText: String?,
            toPlatformText: String? = nil,
            isInMotion: Bool?,
            atStationCode: String?,
            atStationName: String?,
            prevStopCode: String? = nil,
            nextStopCode: String? = nil,
            stopCodes: [String] = [],
            lastPassedIndex: Int = -1,
            stopPlatforms: [String: String] = [:],
            trainLatitude: Double? = nil,
            trainLongitude: Double? = nil,
            trainDistanceToOriginKm: Double? = nil
        ) -> ContentState {
            ContentState(
                kind: .tracking,
                routeLabel: routeLabel,
                departureDate: departureDate,
                arrivalDate: arrivalDate,
                lineName: lineName,
                lineCode: lineCode,
                statusLabel: statusLabel,
                statusDetail: statusDetail,
                fromPlatformText: fromPlatformText,
                toPlatformText: toPlatformText,
                stopPlatforms: stopPlatforms,
                isInMotion: isInMotion,
                atStationCode: atStationCode,
                atStationName: atStationName,
                prevStopCode: prevStopCode,
                nextStopCode: nextStopCode,
                stopCodes: stopCodes,
                lastPassedIndex: lastPassedIndex,
                trainLatitude: trainLatitude,
                trainLongitude: trainLongitude,
                trainDistanceToOriginKm: trainDistanceToOriginKm
            )
        }
    }

    let sessionID: String
    let kind: TripLiveActivityKind
    let routeLabel: String
    let fromCode: String
    let toCode: String
    let fromName: String
    let toName: String
    let lineName: String
    let lineCode: String?
    let tripNumber: String?
    /// Reminder: lead fire time. Tracking: when tracking started.
    let fireDate: Date
    var mode: String? = nil
    var journeyLegs: [TripLiveActivityJourneyLeg]? = nil

    var isBus: Bool { mode == "bus" || (mode == nil && lineCode?.first?.isNumber == true) }
    /// The vehicle you arrive on: a transfer trip ending on a bus shows a bus.
    var vehicleSymbol: String {
        let endsOnBus = journeyLegs?.last.map { $0.mode == "bus" } ?? isBus
        return endsOnBus ? "bus.fill" : "tram.fill"
    }
}

enum ReminderNotificationCategory {
    static let leaveSoon = "GO_LEAVE_SOON"
    static let trackedTrip = "GO_TRACKED_TRIP"
}

/// Maps ServiceataGlance station codes onto an ordered stop list for spine fill.
/// Opt out of default MainActor isolation so widgets/Live Activities can call this off-main.
nonisolated enum LiveActivityStopProgress {
    /// Glance At/Prev/Next either mapped onto a passenger stop, or did not (track codes).
    enum SpineProgress: Equatable {
        /// `SCOT` / `KING` / `HBCH` etc. — not a rider stop on this trip.
        case unknown
        /// Mapped onto the corridor. `-1` means at / before origin (nothing passed yet).
        case matched(lastPassedIndex: Int)
    }

    /// Returns the largest index that should render as **passed** (left behind), or `-1` if none.
    ///
    /// Important: `At` means the train is **currently at** that stop — that stop is not passed yet.
    /// Otherwise a pre-departure train sitting at Union (`At=UN`) would look “Departed”.
    static func lastPassedIndex(
        stopCodes: [String],
        atStationCode: String?,
        prevStopCode: String?,
        nextStopCode: String?
    ) -> Int {
        switch spineProgress(
            stopCodes: stopCodes,
            atStationCode: atStationCode,
            prevStopCode: prevStopCode,
            nextStopCode: nextStopCode
        ) {
        case .unknown:
            return -1
        case .matched(let index):
            return index
        }
    }

    static func spineProgress(
        stopCodes: [String],
        atStationCode: String?,
        prevStopCode: String?,
        nextStopCode: String?
    ) -> SpineProgress {
        guard !stopCodes.isEmpty else { return .unknown }
        let normalized = stopCodes.map { canonicalPassengerCode($0) }

        if let index = index(of: atStationCode, in: normalized) {
            return .matched(lastPassedIndex: index - 1)
        }
        if let index = index(of: prevStopCode, in: normalized) {
            return .matched(lastPassedIndex: index)
        }
        if let next = index(of: nextStopCode, in: normalized), next > 0 {
            // Glance `Next` alone is noisy mid-trip (3519: Next=MD while still before Bloor)
            // and at the terminator (1017: Next=Aldershot). Only trust Next when Prev is
            // the passenger stop immediately before it.
            if let prev = index(of: prevStopCode, in: normalized), prev == next - 1 {
                return .matched(lastPassedIndex: prev)
            }
            return .unknown
        }
        // Glance published codes, but none are passenger stops on this trip
        // (e.g. SCOT, KING, HBCH, CNDA, STWE, PAWE).
        return .unknown
    }

    /// Exact / canonical passenger-stop match. Never prefix-match (`SCOT` ↛ `SC`).
    static func passengerCodesMatch(_ lhs: String?, _ rhs: String) -> Bool {
        guard let lhs else { return false }
        let a = canonicalPassengerCode(lhs)
        let b = canonicalPassengerCode(rhs)
        return !a.isEmpty && a == b
    }

    /// Platform label for a passenger stop from the per-stop map.
    static func platformText(in platforms: [String: String], forStopCode raw: String?) -> String? {
        guard let raw else { return nil }
        let key = canonicalPassengerCode(raw)
        if let text = platforms[key], !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return text
        }
        let upper = normalize(raw)
        if let text = platforms[upper], !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return text
        }
        for (stored, text) in platforms where passengerCodesMatch(stored, raw) {
            if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return text
            }
        }
        return nil
    }

    /// Arc progress for CarPlay and Watch small family views (0.0 ... 1.0).
    ///
    /// - Before departure: 0.0 (empty arc; optional train dot).
    /// - On-board: progresses smoothly along the current leg, bounded by passed stops so a lagging clock
    ///   or early clock stays synchronized with the active corridor segment.
    /// - Nonstop corridor (e.g. UN → EX): progresses smoothly by elapsed time from 0.0 to 1.0.
    /// - At / past destination or arrival time: 1.0 (full solid white arc).
    static func journeyArcProgress(
        start: Date,
        end: Date,
        now: Date,
        stopCodes: [String],
        lastPassedIndex: Int,
        hasDepartedOrigin: Bool,
        trainAlongArc: CGFloat? = nil
    ) -> CGFloat {
        guard hasDepartedOrigin else { return 0 }
        if let trainAlongArc {
            return min(max(trainAlongArc, 0), 1)
        }
        if !hasDepartedOrigin, now < start, lastPassedIndex < 0 { return 0 }
        if now >= end { return 1.0 }

        let total = max(end.timeIntervalSince(start), 60)
        let remaining = max(end.timeIntervalSince(now), 0)
        let elapsed = total - remaining
        let timeProgress = CGFloat(min(max(elapsed / total, 0), 1))

        guard !stopCodes.isEmpty, stopCodes.count >= 2 else { return timeProgress }
        let segmentCount = stopCodes.count - 1
        guard segmentCount > 0 else { return timeProgress }
        if lastPassedIndex >= segmentCount { return 1.0 }

        let currentLegIndex = max(0, lastPassedIndex)
        let lower = CGFloat(currentLegIndex) / CGFloat(segmentCount)
        let upper = CGFloat(min(currentLegIndex + 1, segmentCount)) / CGFloat(segmentCount)
        return min(max(timeProgress, lower), upper)
    }

    private static func normalize(_ code: String) -> String {
        code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
    }

    private static func index(of raw: String?, in normalized: [String]) -> Int? {
        guard let raw else { return nil }
        let code = canonicalPassengerCode(raw)
        guard !code.isEmpty else { return nil }
        return normalized.firstIndex { $0 == code }
    }

    /// Passenger stop identity: GO canonical codes plus a few glance aliases.
    /// Track segments (`SCOT`, `KING`, `HBCH`, `CNDA`, `BATH`, `BATHE`, `STWE`, `PAWE`, etc.) stay unmatched.
    /// Uses `GOStationStopCodes` (nonisolated) — not `GOStation.canonicalStopCode`,
    /// which stays MainActor because the app target defaults types to MainActor.
    private static let nonPassengerTrackSegments: Set<String> = [
        "SCOT", "KING", "HBCH", "CNDA", "BATH", "BATHE", "STWE", "PAWE", "CHEV", "SNDS", "HALS", "DON"
    ]

    private static func canonicalPassengerCode(_ raw: String) -> String {
        let code = normalize(raw)
        guard !code.isEmpty, !nonPassengerTrackSegments.contains(code) else { return "" }
        switch code {
        case "DANF": return "DA"
        default:
            return GOStationStopCodes.canonical(for: code) ?? code
        }
    }
}

extension TripReminderActivityAttributes.ContentState {
    /// Stop the rider is heading to (origin before leave, next station en route, destination on arrival).
    func headingStopCode(fromCode: String, toCode: String, now: Date = Date()) -> String {
        let codes: [String] = {
            if stopCodes.count >= 2 { return stopCodes }
            return [fromCode, toCode].filter { !$0.isEmpty }
        }()

        if now >= arrivalDate { return toCode }

        // Still at origin per glance — keep the origin platform chip even after the clock.
        if LiveActivityStopProgress.passengerCodesMatch(atStationCode, fromCode), isInMotion != true {
            return fromCode
        }

        let leftOrigin = hasPassedBoardingOrigin(fromCode: fromCode, toCode: toCode, now: now)
        if !leftOrigin { return fromCode }

        // Prefer glance Next for the platform chip while moving — spine index can
        // jump ahead when the feed drops (Kennedy P2 → `--` until app reopen).
        if isInMotion != false,
           let glanceNext = trustedGlanceNextPassengerStop(in: codes, fromCode: fromCode, toCode: toCode) {
            return glanceNext
        }

        if LiveActivityStopProgress.passengerCodesMatch(atStationCode, toCode) {
            return toCode
        }

        // Stopped at an intermediate station — heading to the following stop.
        if isInMotion == false, let at = atStationCode,
           let atIndex = codes.firstIndex(where: { LiveActivityStopProgress.passengerCodesMatch($0, at) }),
           atIndex + 1 < codes.count {
            return codes[atIndex + 1]
        }

        let effectiveIndex = effectiveLastPassedIndex(fromCode: fromCode, toCode: toCode, now: now)
        let nextIndex = effectiveIndex >= 0 ? effectiveIndex + 1 : min(1, max(codes.count - 1, 0))
        if nextIndex >= 0, nextIndex < codes.count {
            return codes[nextIndex]
        }
        return toCode
    }

    /// Platform for a corridor stop, falling back to origin/destination fields.
    func platformText(forStopCode code: String?, fromCode: String, toCode: String) -> String? {
        if LiveActivityStopProgress.passengerCodesMatch(code, fromCode),
           let from = fromPlatformText?.trimmingCharacters(in: .whitespacesAndNewlines),
           !from.isEmpty {
            return fromPlatformText
        }
        if LiveActivityStopProgress.passengerCodesMatch(code, toCode),
           let to = toPlatformText?.trimmingCharacters(in: .whitespacesAndNewlines),
           !to.isEmpty {
            return toPlatformText
        }
        if let mapped = LiveActivityStopProgress.platformText(in: stopPlatforms, forStopCode: code) {
            return mapped
        }
        return nil
    }

    func headingPlatformText(fromCode: String, toCode: String, now: Date = Date()) -> String? {
        let heading = headingStopCode(fromCode: fromCode, toCode: toCode, now: now)
        return platformText(forStopCode: heading, fromCode: fromCode, toCode: toCode)
    }

    /// Destination arrival platform from Schedule/Trip (`toPlatformText` or `stopPlatforms`).
    func destinationPlatformText(fromCode: String, toCode: String) -> String? {
        platformText(forStopCode: toCode, fromCode: fromCode, toCode: toCode)
    }

    /// Glance `Next` when Prev is the passenger stop immediately before it.
    /// Lone Next flaps (3519: MD before Bloor; 1017: trip terminator).
    private func trustedGlanceNextPassengerStop(
        in codes: [String],
        fromCode: String,
        toCode: String
    ) -> String? {
        guard let raw = nextStopCode?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else {
            return nil
        }
        guard let nextIndex = codes.firstIndex(where: { LiveActivityStopProgress.passengerCodesMatch($0, raw) }) else {
            return nil
        }
        guard let prev = prevStopCode,
              let prevIndex = codes.firstIndex(where: { LiveActivityStopProgress.passengerCodesMatch($0, prev) }),
              prevIndex == nextIndex - 1 else {
            return nil
        }
        _ = (fromCode, toCode)
        return codes[nextIndex]
    }

    /// Index of the rider's boarding stop on the trip corridor (when known).
    func boardingOriginIndex(fromCode: String, toCode: String) -> Int? {
        let codes = approachCorridorCodes(fromCode: fromCode, toCode: toCode)
        return codes.firstIndex(where: { LiveActivityStopProgress.passengerCodesMatch($0, fromCode) })
    }

    /// True once the train has physically passed the rider's boarding stop — not merely
    /// in motion upstream (e.g. Kitchener train rolling toward Brampton from Bramalea),
    /// and not a glance `Next=` flap (e.g. Appleby while still at Union).
    func hasPassedBoardingOrigin(fromCode: String, toCode: String, now: Date = Date()) -> Bool {
        if DepartureStatus(fromString: statusLabel) == .departed {
            return true
        }

        let departureDate = expectedDepartureDate
        let isPreDeparture = now < departureDate.addingTimeInterval(-60)

        // Pre-departure: if train is at or approaching origin, it has NOT left yet.
        if isPreDeparture {
            if LiveActivityStopProgress.passengerCodesMatch(atStationCode, fromCode) {
                return false
            }
            if OriginBoardingState.isStoppedAtOrigin(
                fromCode: fromCode,
                atStationCode: atStationCode,
                isInMotion: isInMotion
            ) {
                return false
            }
            if let km = trainDistanceToOriginKm,
               km > Self.trainAtOriginDistanceThresholdKm {
                return false
            }
        }

        let codes = approachCorridorCodes(fromCode: fromCode, toCode: toCode)
        guard let originIndex = boardingOriginIndex(fromCode: fromCode, toCode: toCode) else {
            return false
        }

        // A spine already past the origin wins; otherwise GO's "in motion" at the origin
        // is a late train dwelling until the departure is 2+ min overdue (Nov 13 QA: 1007).
        if lastPassedIndex < originIndex,
           LiveActivityStopProgress.passengerCodesMatch(atStationCode, fromCode),
           now < departureDate.addingTimeInterval(Self.originDwellGrace(statusDetail: statusDetail)) {
            return false
        }

        if let at = atStationCode,
           let atIndex = codes.firstIndex(where: { LiveActivityStopProgress.passengerCodesMatch($0, at) }) {
            if atIndex > originIndex { return true }
            if atIndex < originIndex { return false }
            if isPreDeparture { return false }
            // Confirmed still at the origin stop, past the departure window, and not
            // reported moving: trust the live position over the clock below — a long
            // boarding dwell during an escalating delay is not evidence of departure
            // (3982: NextService kept re-predicting departure a few minutes out every
            // poll, so the clock alone would otherwise flip this to "Departed" while
            // the train was still confirmed sitting at the platform). A confirmed
            // `isInMotion == true` still falls through to the motion/clock heuristic
            // below (handles stale GPS snap-to-stop, e.g. trip 1017).
            if isInMotion != true { return false }
        }

        if isPreDeparture {
            return false
        }

        // Past departure: left the boarding platform when rolling away from origin.
        if isInMotion == true,
           LiveActivityStopProgress.passengerCodesMatch(prevStopCode, fromCode),
           !LiveActivityStopProgress.passengerCodesMatch(atStationCode, fromCode) {
            return true
        }

        // Spine index is clamped upstream until leave evidence — safe to trust here.
        if lastPassedIndex >= originIndex {
            return true
        }

        // Motion or distance alone can't tell a train approaching the stop from one leaving
        // it (Nov 13 QA: 6316, 9021, 7421, 3022), so the clock needs the dwell grace.
        let graceEnded = now >= departureDate.addingTimeInterval(Self.originDwellGraceSeconds)
        if isInMotion == true, graceEnded {
            return true
        }
        if let km = trainDistanceToOriginKm, km > Self.trainAtOriginDistanceThresholdKm, graceEnded {
            return true
        }

        return false
    }

    /// Conservative timetable progress floor index for passed stations when live GPS/glance is absent or lagging.
    func timetableProgressFloorIndex(fromCode: String, toCode: String, now: Date = Date()) -> Int {
        let codes: [String] = {
            if stopCodes.count >= 2 { return stopCodes }
            return [fromCode, toCode].filter { !$0.isEmpty }
        }()
        guard codes.count >= 2 else { return -1 }
        guard hasPassedBoardingOrigin(fromCode: fromCode, toCode: toCode, now: now) else { return -1 }

        if now >= arrivalDate {
            return codes.count - 1
        }

        if let stopTimes, stopTimes.count == codes.count,
           let floor = Self.scheduledStopFloorIndex(stopTimes: stopTimes, arrivalDate: arrivalDate, now: now) {
            return max(floor, 0)
        }

        let total = arrivalDate.timeIntervalSince(departureDate)
        guard total > 60 else { return 0 }
        let elapsed = now.timeIntervalSince(departureDate)
        guard elapsed > 0 else { return 0 }

        let fraction = min(max(elapsed / total, 0.0), 0.99)
        let floorIndex = Int(floor(fraction * Double(codes.count - 1)))
        return min(max(floorIndex, 0), codes.count - 2)
    }

    /// Last stop whose timetable time (moved by the live arrival delay) is behind us.
    /// Stops are unevenly spaced — Union→Bloor is 10 of 45 minutes (trip 3625), so even
    /// spacing called Bloor passed four minutes early. Never reaches the destination.
    static func scheduledStopFloorIndex(stopTimes: [Date], arrivalDate: Date, now: Date) -> Int? {
        guard stopTimes.count >= 2, let last = stopTimes.last,
              zip(stopTimes, stopTimes.dropFirst()).allSatisfy({ $0.0 <= $0.1 }) else {
            return nil
        }
        let shift = max(0, arrivalDate.timeIntervalSince(last))
        let passed = stopTimes.lastIndex { $0.addingTimeInterval(shift + 30) <= now } ?? -1
        return min(passed, stopTimes.count - 2)
    }

    /// The effective passed station index combining live glance progress with timetable floor.
    func effectiveLastPassedIndex(fromCode: String, toCode: String, now: Date = Date()) -> Int {
        let codes: [String] = {
            if stopCodes.count >= 2 { return stopCodes }
            return [fromCode, toCode].filter { !$0.isEmpty }
        }()
        guard !codes.isEmpty else { return lastPassedIndex }

        if statusLabel.localizedCaseInsensitiveContains("arrived")
            || LiveActivityStopProgress.passengerCodesMatch(atStationCode, toCode)
            || now >= arrivalDate {
            return codes.count - 1
        }

        guard hasPassedBoardingOrigin(fromCode: fromCode, toCode: toCode, now: now) else {
            if let fromIndex = codes.firstIndex(where: { LiveActivityStopProgress.passengerCodesMatch($0, fromCode) }) {
                return min(lastPassedIndex, fromIndex - 1)
            }
            return lastPassedIndex
        }

        var passed = lastPassedIndex
        let timeFloor = timetableProgressFloorIndex(fromCode: fromCode, toCode: toCode, now: now)
        passed = max(passed, timeFloor)
        return min(passed, codes.count - 1)
    }

    /// Stop code for the next passenger stop ahead (same index as the “Next stop” UI).
    func nextPassengerStopCode(fromCode: String, toCode: String, now: Date = Date()) -> String? {
        let codes: [String] = {
            if stopCodes.count >= 2 { return stopCodes }
            return [fromCode, toCode].filter { !$0.isEmpty }
        }()
        guard !codes.isEmpty else { return nil }

        if !hasPassedBoardingOrigin(fromCode: fromCode, toCode: toCode, now: now) {
            return fromCode
        }

        let effectiveIndex = effectiveLastPassedIndex(fromCode: fromCode, toCode: toCode, now: now)
        let spineNextIndex: Int
        if effectiveIndex >= 0 {
            spineNextIndex = effectiveIndex + 1
        } else if let originIndex = codes.firstIndex(where: { LiveActivityStopProgress.passengerCodesMatch($0, fromCode) }) {
            spineNextIndex = originIndex + 1
        } else {
            spineNextIndex = min(1, codes.count - 1)
        }

        // When glance publishes Next ahead of a lagging spine index (trip 3823), prefer it.
        if let glanceNext = nextStopCode?.trimmingCharacters(in: .whitespacesAndNewlines),
           !glanceNext.isEmpty,
           let glanceIndex = codes.firstIndex(where: { LiveActivityStopProgress.passengerCodesMatch($0, glanceNext) }),
           glanceIndex >= spineNextIndex,
           glanceIndex < codes.count {
            return codes[glanceIndex]
        }

        guard spineNextIndex < codes.count else { return codes.last }
        return codes[spineNextIndex]
    }

    /// Notification candidates use the resolved passenger spine, not raw Glance Next.
    /// A stale At field is not arrival evidence while moving (trip 1977).
    func intermediateStopNotificationCodes(fromCode: String, toCode: String, now: Date = Date()) -> (approaching: String?, reached: String?) {
        guard now < arrivalDate,
              let origin = stopCodes.firstIndex(where: { LiveActivityStopProgress.passengerCodesMatch($0, fromCode) }),
              let destination = stopCodes.firstIndex(where: { LiveActivityStopProgress.passengerCodesMatch($0, toCode) }),
              destination > origin + 1,
              hasPassedBoardingOrigin(fromCode: fromCode, toCode: toCode, now: now) else {
            return (nil, nil)
        }
        func index(_ code: String?) -> Int? {
            guard let code else { return nil }
            return stopCodes.firstIndex(where: { LiveActivityStopProgress.passengerCodesMatch($0, code) })
        }
        if isInMotion == false {
            guard let at = index(atStationCode), at > origin, at < destination,
                  lastPassedIndex <= at, (index(prevStopCode) ?? -1) <= at else { return (nil, nil) }
            return (nil, stopCodes[at])
        }
        guard isInMotion == true || index(prevStopCode) != nil || index(nextStopCode) != nil else { return (nil, nil) }
        var next = max(lastPassedIndex + 1, origin + 1)
        if let liveNext = index(nextStopCode) { next = max(next, liveNext) }
        // Moving At/Prev can advance beyond a stale field that held back the spine.
        // Do not interpolate stop alerts from equal timetable segments.
        if isInMotion == true {
            if let previous = index(prevStopCode) { next = max(next, previous + 1) }
            if let at = index(atStationCode) { next = max(next, at + 1) }
        }
        guard next > origin, next < destination else { return (nil, nil) }
        return (stopCodes[next], nil)
    }

    /// Estimated corridor arrival for a stop — linear between origin departure and destination arrival.
    /// Destination uses `arrivalDate`; intermediates interpolate by spine position.
    func estimatedArrivalDate(forStopCode stopCode: String, fromCode: String, toCode: String) -> Date {
        if LiveActivityStopProgress.passengerCodesMatch(stopCode, toCode) {
            return arrivalDate
        }

        let codes: [String] = {
            if stopCodes.count >= 2 { return stopCodes }
            return [fromCode, toCode].filter { !$0.isEmpty }
        }()
        guard codes.count >= 2,
              let fromIndex = codes.firstIndex(where: { LiveActivityStopProgress.passengerCodesMatch($0, fromCode) }),
              let toIndex = codes.firstIndex(where: { LiveActivityStopProgress.passengerCodesMatch($0, toCode) }),
              let stopIndex = codes.firstIndex(where: { LiveActivityStopProgress.passengerCodesMatch($0, stopCode) }),
              toIndex > fromIndex,
              stopIndex >= fromIndex,
              stopIndex <= toIndex else {
            return arrivalDate
        }

        let span = toIndex - fromIndex
        let offset = stopIndex - fromIndex
        let fraction = Double(offset) / Double(span)
        let duration = max(arrivalDate.timeIntervalSince(departureDate), 60)
        return departureDate.addingTimeInterval(duration * fraction)
    }
}

// MARK: - Train approach (commute pre-board)

extension TripReminderActivityAttributes.ContentState {
    /// Within ~300 m of the boarding station — treat as at-platform, not upstream.
    static let trainAtOriginDistanceThresholdKm = 0.3
    static let originDwellGraceSeconds: TimeInterval = 120

    /// A late train's live delay trails its dwell by 2-3 min, so GO's At=origin + motion needs
    /// longer before it counts as a departure (Nov 13 QA: 9029 sat 33 min at Pickering).
    /// Mirrors the server's `LATE_ORIGIN_DWELL_GRACE_SECONDS`.
    static func originDwellGrace(statusDetail: String?) -> TimeInterval {
        let digits = statusDetail?.trimmingCharacters(in: .whitespaces)
        guard let digits, digits.hasPrefix("+"),
              let minutes = Int(digits.dropFirst().prefix(while: \.isNumber)), minutes >= 3 else {
            return originDwellGraceSeconds
        }
        return 300
    }

    /// Display-side board-by countdown: keeps the predicted departure in `liveDepartureDate`
    /// and counts down to `DepartureBoardBy.date`. A stale feed in the last 10 min counts to
    /// the timetable instead (trip 3860).
    func withBoardByCountdown(
        scheduledDeparture: Date,
        hasLeftOrigin: Bool
    ) -> Self {
        var state = self
        state.scheduledDepartureDate = scheduledDeparture
        guard !hasLeftOrigin else { return state }
        let boardBy = DepartureBoardBy.date(scheduled: scheduledDeparture, predicted: departureDate)
        guard boardBy != departureDate else { return state }
        return state.replacingDepartureDate(boardBy, live: departureDate)
    }

    func replacingDepartureDate(_ date: Date, live: Date?) -> Self {
        var copy = Self(
            kind: kind, routeLabel: routeLabel, departureDate: date, arrivalDate: arrivalDate,
            lineName: lineName, lineCode: lineCode, statusLabel: statusLabel, statusDetail: statusDetail,
            statusKey: statusKey, fromPlatformText: fromPlatformText, toPlatformText: toPlatformText,
            stopPlatforms: stopPlatforms, isInMotion: isInMotion, atStationCode: atStationCode,
            atStationName: atStationName, prevStopCode: prevStopCode, nextStopCode: nextStopCode,
            stopCodes: stopCodes, lastPassedIndex: lastPassedIndex, trainLatitude: trainLatitude,
            trainLongitude: trainLongitude, trainDistanceToOriginKm: trainDistanceToOriginKm,
            observedAt: observedAt
        )
        copy.fromPlatformConfirmed = fromPlatformConfirmed
        copy.stopTimes = stopTimes
        copy.liveDepartureDate = live
        copy.scheduledDepartureDate = scheduledDepartureDate
        return copy
    }

    /// Countdown target for a stale feed before departure: the timetable once within 10 min of it.
    func staleDepartureTarget(now: Date) -> Date {
        guard let scheduled = scheduledDepartureDate,
              now >= scheduled.addingTimeInterval(-DepartureBoardBy.finalApproachWindow) else {
            return departureDate
        }
        return min(departureDate, scheduled)
    }

    /// Max corridor distance used to place the CarPlay approach arc dot.
    static let trainApproachArcMaxDistanceKm = 25.0

    /// Ordered passenger stop codes for approach heuristics (live spine or from→to).
    func approachCorridorCodes(fromCode: String, toCode: String) -> [String] {
        if stopCodes.count >= 2 { return stopCodes }
        return [fromCode, toCode].filter { !$0.isEmpty }
    }

    /// Formatted train → boarding-station distance for CarPlay / status strip.
    func trainDistanceToOriginLabel() -> String? {
        guard let km = trainDistanceToOriginKm, km > Self.trainAtOriginDistanceThresholdKm else {
            return nil
        }
        if km < 1 {
            return "< 1 km"
        }
        if km < 10 {
            return String(format: "%.1f km", km)
        }
        return String(format: "%.0f km", km.rounded())
    }

    /// Stops between the train’s last known position and the boarding stop (when glance provides prev/next).
    func trainApproachingOriginStopsAway(fromCode: String, toCode: String) -> Int? {
        let codes = approachCorridorCodes(fromCode: fromCode, toCode: toCode)
        guard let fromIndex = codes.firstIndex(where: {
            LiveActivityStopProgress.passengerCodesMatch($0, fromCode)
        }) else {
            return nil
        }

        if LiveActivityStopProgress.passengerCodesMatch(atStationCode, fromCode) {
            return nil
        }

        if let at = atStationCode,
           let atIndex = codes.firstIndex(where: { LiveActivityStopProgress.passengerCodesMatch($0, at) }),
           atIndex < fromIndex {
            return fromIndex - atIndex
        }

        if let next = nextStopCode,
           let nextIndex = codes.firstIndex(where: { LiveActivityStopProgress.passengerCodesMatch($0, next) }),
           nextIndex < fromIndex {
            return fromIndex - nextIndex
        }

        if let next = nextStopCode,
           LiveActivityStopProgress.passengerCodesMatch(next, fromCode),
           let prev = prevStopCode,
           let prevIndex = codes.firstIndex(where: { LiveActivityStopProgress.passengerCodesMatch($0, prev) }),
           prevIndex < fromIndex {
            return fromIndex - prevIndex
        }

        return nil
    }

    /// 0…1 arc position for the tram dot while the train is still upstream of the boarding stop.
    func trainApproachArcProgress(fromCode: String, toCode: String) -> CGFloat? {
        if let km = trainDistanceToOriginKm, km > Self.trainAtOriginDistanceThresholdKm {
            let ratio = min(km / Self.trainApproachArcMaxDistanceKm, 1)
            return CGFloat(max(0.05, 0.45 * (1 - ratio)))
        }

        let codes = approachCorridorCodes(fromCode: fromCode, toCode: toCode)
        guard let fromIndex = codes.firstIndex(where: {
            LiveActivityStopProgress.passengerCodesMatch($0, fromCode)
        }) else {
            return isInMotion == true ? 0.18 : 0.1
        }

        if let at = atStationCode,
           let atIndex = codes.firstIndex(where: { LiveActivityStopProgress.passengerCodesMatch($0, at) }),
           atIndex < fromIndex {
            let corridorSpan = max(codes.count - 1, 1)
            let upstream = Double(atIndex) / Double(corridorSpan)
            return CGFloat(max(0.05, min(0.42, upstream * 0.4 + 0.05)))
        }

        if let stopsAway = trainApproachingOriginStopsAway(fromCode: fromCode, toCode: toCode) {
            let ratio = min(Double(stopsAway) / 4.0, 1.0)
            return CGFloat(max(0.05, 0.45 * (1 - ratio)))
        }

        if isInMotion == true {
            return 0.18
        }
        return 0.1
    }

    /// Stop-based fallback when GPS is missing — e.g. "AT MALTON" or "2 STOPS AWAY".
    func trainApproachingOriginFallbackLabel(fromCode: String, toCode: String) -> String? {
        let codes = approachCorridorCodes(fromCode: fromCode, toCode: toCode)
        guard let fromIndex = codes.firstIndex(where: {
            LiveActivityStopProgress.passengerCodesMatch($0, fromCode)
        }) else {
            return nil
        }

        if LiveActivityStopProgress.passengerCodesMatch(atStationCode, fromCode) {
            return nil
        }

        if let at = atStationCode,
           let atIndex = codes.firstIndex(where: { LiveActivityStopProgress.passengerCodesMatch($0, at) }),
           atIndex < fromIndex {
            let label = atStationName?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let label, !label.isEmpty {
                return "AT \(label.uppercased())"
            }
            return "AT \(at.uppercased())"
        }

        if let next = nextStopCode,
           let nextIndex = codes.firstIndex(where: { LiveActivityStopProgress.passengerCodesMatch($0, next) }),
           nextIndex < fromIndex {
            let stopsAway = fromIndex - nextIndex
            if stopsAway == 1 { return "1 STOP AWAY" }
            if stopsAway > 1 { return "\(stopsAway) STOPS AWAY" }
        }

        if let next = nextStopCode,
           LiveActivityStopProgress.passengerCodesMatch(next, fromCode),
           let prev = prevStopCode,
           let prevIndex = codes.firstIndex(where: { LiveActivityStopProgress.passengerCodesMatch($0, prev) }),
           prevIndex < fromIndex {
            let stopsAway = fromIndex - prevIndex
            if stopsAway == 1 { return "1 STOP AWAY" }
            if stopsAway > 1 { return "\(stopsAway) STOPS AWAY" }
        }

        return nil
    }

    /// Lock Screen approach bar — only when we have GPS or glance upstream position, not at platform.
    func shouldShowTrainApproachProgressLine(
        fromCode: String,
        toCode: String,
        hasLeftOrigin: Bool
    ) -> Bool {
        guard !hasLeftOrigin else { return false }

        if OriginBoardingState.isStoppedAtOrigin(
            fromCode: fromCode,
            atStationCode: atStationCode,
            isInMotion: isInMotion
        ) {
            return false
        }

        if let km = trainDistanceToOriginKm,
           km > Self.trainAtOriginDistanceThresholdKm,
           trainLatitude != nil,
           trainLongitude != nil {
            return true
        }

        if trainApproachingOriginStopsAway(fromCode: fromCode, toCode: toCode) != nil {
            return true
        }

        let codes = approachCorridorCodes(fromCode: fromCode, toCode: toCode)
        guard let fromIndex = codes.firstIndex(where: {
            LiveActivityStopProgress.passengerCodesMatch($0, fromCode)
        }),
              let at = atStationCode,
              let atIndex = codes.firstIndex(where: {
                  LiveActivityStopProgress.passengerCodesMatch($0, at)
              }),
              atIndex < fromIndex else {
            return false
        }
        return true
    }

    /// 0…1 fill — higher when the train is closer to the boarding stop (GPS or glance only).
    func trainApproachProgressLineFill(fromCode: String, toCode: String) -> CGFloat {
        if let km = trainDistanceToOriginKm,
           km > Self.trainAtOriginDistanceThresholdKm {
            let ratio = min(km / Self.trainApproachArcMaxDistanceKm, 1)
            return CGFloat(max(0.08, min(0.95, 1 - ratio)))
        }

        if let stopsAway = trainApproachingOriginStopsAway(fromCode: fromCode, toCode: toCode),
           stopsAway > 0 {
            let ratio = min(Double(stopsAway) / 5.0, 1.0)
            return CGFloat(max(0.08, min(0.95, 1 - ratio * 0.9)))
        }

        let codes = approachCorridorCodes(fromCode: fromCode, toCode: toCode)
        if let fromIndex = codes.firstIndex(where: {
            LiveActivityStopProgress.passengerCodesMatch($0, fromCode)
        }),
           let at = atStationCode,
           let atIndex = codes.firstIndex(where: {
               LiveActivityStopProgress.passengerCodesMatch($0, at)
           }),
           atIndex < fromIndex {
            let stopsRemaining = fromIndex - atIndex
            let corridorSpan = max(codes.count - 1, 1)
            let ratio = Double(stopsRemaining) / Double(corridorSpan)
            return CGFloat(max(0.08, min(0.92, 1 - ratio * 0.85)))
        }

        return 0.08
    }

    /// CarPlay / compact approach line — GPS km toward boarding, or glance upstream stop.
    /// Prefer pairing with boarding station name at the call site (“8.5 km to Brampton”).
    func carPlayTrainLocationLine(fromCode: String, toCode: String) -> String? {
        if let km = trainDistanceToOriginLabel() {
            return km
        }
        return trainApproachingOriginFallbackLabel(fromCode: fromCode, toCode: toCode)
    }
}

// MARK: - Transit Date Parser
nonisolated public enum TransitDateParser {
    private static let formatterCache = TransitDateFormatterCache()
    /// Parses API full date-time strings like "yyyy-MM-dd HH:mm:ss" or "yyyyMMddHHmmss",
    /// gracefully handling GTFS/Metrolinx post-midnight hours >= 24 (e.g. "2026-09-24 24:20:00" -> Sep 25 00:20:00).
    nonisolated public static func parseAPIDateTime(_ raw: String?) -> Date? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }

        if let standardDate = formatterCache.parse(raw, format: "yyyy-MM-dd HH:mm:ss") {
            return standardDate
        }

        // Check for post-midnight hours >= 24 in "yyyy-MM-dd HH:mm:ss"
        // E.g. "2026-09-24 24:20:00" or "2026-09-24 25:22:15"
        let spaceParts = raw.split(separator: " ")
        if spaceParts.count == 2 {
            let datePart = String(spaceParts[0])
            let timePart = String(spaceParts[1])
            let timeComponents = timePart.split(separator: ":")
            if timeComponents.count >= 2, let hour = Int(timeComponents[0]), hour >= 24 {
                let daysToAdd = hour / 24
                let modHour = hour % 24
                let min = timeComponents[1]
                let sec = timeComponents.count > 2 ? timeComponents[2] : "00"
                let normalizedString = "\(datePart) \(String(format: "%02d", modHour)):\(min):\(sec)"
                if let baseDate = formatterCache.parse(normalizedString, format: "yyyy-MM-dd HH:mm:ss") {
                    return baseDate.addingTimeInterval(TimeInterval(daysToAdd * 86400))
                }
            }
        }

        // Try compact "yyyyMMddHHmmss" (e.g. sortingTime 14 digits)
        if raw.count == 14, raw.allSatisfy(\.isNumber) {
            let hourStartIndex = raw.index(raw.startIndex, offsetBy: 8)
            let hourEndIndex = raw.index(hourStartIndex, offsetBy: 2)
            if let hour = Int(raw[hourStartIndex..<hourEndIndex]), hour >= 24 {
                let daysToAdd = hour / 24
                let modHour = hour % 24
                var normalized = raw
                normalized.replaceSubrange(hourStartIndex..<hourEndIndex, with: String(format: "%02d", modHour))
                if let baseDate = formatterCache.parse(normalized, format: "yyyyMMddHHmmss") {
                    return baseDate.addingTimeInterval(TimeInterval(daysToAdd * 86400))
                }
            } else {
                if let date = formatterCache.parse(raw, format: "yyyyMMddHHmmss") {
                    return date
                }
            }
        }

        // Fallback to time-only parsing
        return parseTransitTime(raw)
    }

    /// Parses clock-only strings ("HH:mm", "HH:mm:ss", "24:20", "25:22:00").
    /// Normalized to a base Date, adding +1 day for hours >= 24.
    nonisolated public static func parseTransitTime(_ raw: String?) -> Date? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }

        let timeParts = raw.split(separator: ":")
        if timeParts.count >= 2, let hour = Int(timeParts[0]) {
            let daysToAdd = hour / 24
            let modHour = hour % 24
            let min = timeParts[1]
            let sec = timeParts.count > 2 ? timeParts[2] : nil

            if let sec {
                let norm = "\(String(format: "%02d", modHour)):\(min):\(sec)"
                if let date = formatterCache.parse(norm, format: "HH:mm:ss") {
                    return daysToAdd > 0 ? date.addingTimeInterval(TimeInterval(daysToAdd * 86400)) : date
                }
            } else {
                let norm = "\(String(format: "%02d", modHour)):\(min)"
                if let date = formatterCache.parse(norm, format: "HH:mm") {
                    return daysToAdd > 0 ? date.addingTimeInterval(TimeInterval(daysToAdd * 86400)) : date
                }
            }
        }

        return nil
    }

    /// Builds a Date anchored to the calendar day of `reference`.
    /// Handles full date strings, post-midnight hours >= 24, and midnight crossings (where arrival < departure).
    nonisolated public static func parseTransitDateWithReference(
        _ raw: String?,
        reference: Date,
        isArrival: Bool = false
    ) -> Date? {
        guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }

        // If it contains a date separator "-", try full date parsing first
        if raw.contains("-") {
            if let fullDate = parseAPIDateTime(raw) {
                if isArrival && fullDate <= reference {
                    let nextDay = fullDate.addingTimeInterval(86400)
                    if nextDay > reference && nextDay.timeIntervalSince(reference) <= 6 * 3600 {
                        return nextDay
                    }
                }
                return fullDate
            }
        }

        // Time-only component parsing
        let timeParts = raw.split(separator: ":")
        guard timeParts.count >= 2, let rawHour = Int(timeParts[0]), let min = Int(timeParts[1]) else {
            return parseAPIDateTime(raw)
        }
        let sec = timeParts.count > 2 ? (Int(timeParts[2]) ?? 0) : 0

        let daysToAdd = rawHour / 24
        let clockHour = rawHour % 24

        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Toronto") ?? .current

        var components = calendar.dateComponents([.year, .month, .day], from: reference)
        components.hour = clockHour
        components.minute = min
        components.second = sec

        guard var date = calendar.date(from: components) else { return nil }
        if daysToAdd > 0 {
            date = calendar.date(byAdding: .day, value: daysToAdd, to: date) ?? date.addingTimeInterval(TimeInterval(daysToAdd * 86400))
        }

        // Invariant: if this is an arrival time and it lands before or at departure reference,
        // it may have crossed midnight without 24:xx notation (e.g. depart 23:50, arrive 00:30).
        if isArrival && date <= reference {
            let nextDay = calendar.date(byAdding: .day, value: 1, to: date) ?? date.addingTimeInterval(86400)
            if nextDay > reference && nextDay.timeIntervalSince(reference) <= 6 * 3600 {
                date = nextDay
            }
        }

        return date
    }

    /// Shifts `date` by whole days so it lands near the trip it describes: departures within
    /// [anchor − 12h, anchor + 12h), arrivals within [anchor − 6h, anchor + 18h). Use it only
    /// when `anchor` is the trip's own departure, never a start-of-day reference.
    nonisolated public static func snapToTripDay(_ date: Date, anchor: Date, isArrival: Bool = false) -> Date {
        let lower = anchor.addingTimeInterval(-Double(isArrival ? 6 : 12) * 3600)
        let days = floor(date.timeIntervalSince(lower) / 86400)
        guard days != 0 else { return date }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "America/Toronto") ?? .current
        return calendar.date(byAdding: .day, value: -Int(days), to: date)
            ?? date.addingTimeInterval(-days * 86400)
    }

    /// Enforces that arrivalDate is strictly after departureDate.
    /// If arrival <= departure, attempts a +1 day shift (midnight crossing) or falls back to minimum travel time.
    nonisolated public static func sanitizeArrivalDate(departureDate: Date, arrivalDate: Date, fallbackMinutes: Int = 30) -> Date {
        if arrivalDate > departureDate {
            return arrivalDate
        }
        let nextDay = arrivalDate.addingTimeInterval(86400)
        if nextDay > departureDate && nextDay.timeIntervalSince(departureDate) <= 6 * 3600 {
            return nextDay
        }
        return departureDate.addingTimeInterval(TimeInterval(max(15, fallbackMinutes) * 60))
    }

    /// GO corridor trips are rarely longer than a few hours; ~24h+ spans are almost always a
    /// post-midnight calendar mismatch (departure on service day, arrival on the real next day).
    nonisolated public static func reconcileCorridorTravelDates(
        departure: Date,
        arrival: Date,
        maxPlausibleMinutes: Int = 6 * 60
    ) -> (departure: Date, arrival: Date) {
        let minutes = Int(round(arrival.timeIntervalSince(departure) / 60))
        if minutes > 0 && minutes <= maxPlausibleMinutes {
            return (departure, arrival)
        }

        let departForward = departure.addingTimeInterval(86400)
        let forwardMinutes = Int(round(arrival.timeIntervalSince(departForward) / 60))
        if forwardMinutes > 0 && forwardMinutes <= maxPlausibleMinutes {
            return (departForward, arrival)
        }

        let arrivalBack = arrival.addingTimeInterval(-86400)
        let backMinutes = Int(round(arrivalBack.timeIntervalSince(departure) / 60))
        if backMinutes > 0 && backMinutes <= maxPlausibleMinutes {
            return (departure, arrivalBack)
        }

        let sanitized = sanitizeArrivalDate(departureDate: departure, arrivalDate: arrival)
        return (departure, sanitized)
    }

    /// Travel time between two corridor endpoints, correcting implausible multi-hour spans.
    nonisolated public static func corridorTravelMinutes(departure: Date, arrival: Date) -> Int {
        let reconciled = reconcileCorridorTravelDates(departure: departure, arrival: arrival)
        return max(1, Int(round(reconciled.arrival.timeIntervalSince(reconciled.departure) / 60)))
    }
}


/// Rider-facing counts exclude boarding and include the destination.
enum PassengerStopCount {
    nonisolated static func total<Stop>(in orderedStops: [Stop], excluding skipped: (Stop) -> Bool = { _ in false }) -> Int {
        orderedStops.dropFirst().filter { !skipped($0) }.count
    }

    nonisolated static func includingDestination(intermediateStops: Int) -> Int {
        max(0, intermediateStops) + 1
    }

    nonisolated static func remaining(orderedStopCount: Int, lastPassedIndex: Int) -> Int {
        max(0, orderedStopCount - 1 - max(0, lastPassedIndex))
    }

    nonisolated static func label(_ count: Int) -> String {
        String(localized: "\(count) stops", comment: "Count of remaining stops on a leg, e.g. '3 stops'")
    }
}

/// Stable, compact journey metadata available to the widget even when the app is suspended.
/// Parallel arrays avoid repeating field names for every bus stop in ActivityKit's payload.
nonisolated struct TripLiveActivityJourneyLeg: Codable, Hashable {
    let route: String
    let mode: String
    let colorHex: String
    let stopCodes: [String]
    let stopNames: [String]
    let stopTimes: [Date?]
    var hasKnownStoppingPattern: Bool = true

    var departure: Date? { stopTimes.first ?? nil }
    var arrival: Date? { stopTimes.last ?? nil }
    var boardingName: String { stopNames.first ?? String(localized: "Boarding stop", comment: "Fallback name for the first stop of a leg when no stop name is known") }
    var alightingName: String { stopNames.last ?? String(localized: "Destination", comment: "Fallback name for the last stop of a leg when no stop name is known") }
}

/// Schedule-based bus guidance. Never infer a stop count from endpoint-only fallback data.
nonisolated enum TripLiveActivityJourneyProgress {
    enum Phase: Equatable { case boarding, riding, transfer, arrived }
    struct Guidance {
        let legIndex: Int
        let phase: Phase
        let remainingStops: Int?
        let nextStopName: String?
        let lastPassedIndex: Int
    }

    static func guidance(legs: [TripLiveActivityJourneyLeg], now: Date) -> Guidance? {
        guard !legs.isEmpty else { return nil }
        let index = legs.firstIndex { ($0.arrival ?? .distantFuture) > now } ?? legs.count - 1
        let leg = legs[index]
        if let arrival = legs.last?.arrival, now >= arrival {
            return Guidance(legIndex: index, phase: .arrived, remainingStops: 0, nextStopName: nil,
                            lastPassedIndex: max(0, leg.stopCodes.count - 1))
        }
        if let departure = leg.departure, now < departure {
            return Guidance(legIndex: index, phase: index == 0 ? .boarding : .transfer,
                            remainingStops: nil, nextStopName: nil, lastPassedIndex: -1)
        }
        let passed = leg.stopTimes.indices.last { i in
            guard let date = leg.stopTimes[i] else { return false }
            return date <= now
        } ?? 0
        let known = leg.hasKnownStoppingPattern && leg.stopCodes.count >= 2
            && leg.stopTimes.count == leg.stopCodes.count && leg.stopTimes.allSatisfy { $0 != nil }
        let next = passed + 1
        return Guidance(legIndex: index, phase: .riding,
                        remainingStops: known ? max(0, leg.stopCodes.count - next) : nil,
                        nextStopName: known && next < leg.stopNames.count && !leg.stopNames[next].isEmpty ? leg.stopNames[next] : nil,
                        lastPassedIndex: passed)
    }
}

/// Immutable formatter configurations and bounded result reuse avoid rebuilding
/// ICU formatters in large timetable loops. Locking also supports concurrent parsing.
nonisolated private final class TransitDateFormatterCache: @unchecked Sendable {
    private let lock = NSLock()
    private var formatters: [String: DateFormatter] = [:]
    private var dates: [String: Date] = [:]

    func parse(_ raw: String, format: String) -> Date? {
        lock.lock()
        defer { lock.unlock() }
        let key = format + "|" + raw
        if let cached = dates[key] { return cached }
        let formatter: DateFormatter
        if let existing = formatters[format] { formatter = existing }
        else {
            formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_CA_POSIX")
            formatter.timeZone = TimeZone(identifier: "America/Toronto")!
            formatter.dateFormat = format
            formatters[format] = formatter
        }
        guard let date = formatter.date(from: raw) else { return nil }
        if dates.count >= 4096 { dates.removeAll(keepingCapacity: true) }
        dates[key] = date
        return date
    }
}

/// How sure a platform token is. Confirmed tokens carry no marker ("9"); the timetable's say
/// "9 · Scheduled"; our own guesses (Union history, learned patterns, usual-platform table)
/// say "9 · Likely". Only a platform GO published may be called scheduled.
nonisolated enum PlatformCertainty: Int, Comparable, Sendable {
    case likely, scheduled, confirmed

    static let scheduledMarker = " · Scheduled"
    static let likelyMarker = " · Likely"

    init(token raw: String?) {
        let lower = raw?.lowercased() ?? ""
        if lower.contains("likely") || lower.contains("predicted") {
            self = .likely
        } else if lower.contains("scheduled") {
            self = .scheduled
        } else {
            self = .confirmed
        }
    }

    static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }

    /// Adds the marker unless the token already carries one.
    static func mark(_ platform: String, as certainty: Self) -> String {
        guard certainty != .confirmed, Self(token: platform) == .confirmed else { return platform }
        return platform + (certainty == .likely ? likelyMarker : scheduledMarker)
    }

    /// A platform number copied out of `source`: stays bare unless the source was a guess, so a
    /// guess can't come back as scheduled.
    static func keepingGuess(_ number: String, from source: String?) -> String {
        Self(token: source) == .likely ? mark(number, as: .likely) : number
    }

    static func stripMarkers(_ raw: String) -> String {
        [scheduledMarker, likelyMarker, " (Scheduled)"].reduce(raw) {
            $0.replacingOccurrences(of: $1, with: "", options: .caseInsensitive)
        }
    }

    /// SF Symbol drawn before the number.
    var symbolName: String {
        switch self {
        case .confirmed: return "figure.walk"
        case .scheduled: return "calendar.badge.clock"
        case .likely: return "sparkles"
        }
    }
}

/// A native system timer keeps ticking when the app/extension cannot execute.
nonisolated enum LiveActivityClockPolicy {
    static let freshnessInterval: TimeInterval = 120

    static func timerInterval(until target: Date, now: Date = Date()) -> ClosedRange<Date> {
        min(now, target.addingTimeInterval(-1))...target
    }

    /// "12 minutes" counting down to `target` and stopping at "0 minutes". A stale Live
    /// Activity is rendered once and not again until the next push, so a format that
    /// counts past its target would read "Departure in 19 minutes" after the train left.
    static func minutesCountdown(until target: Date, now: Date = Date(), maxFieldCount: Int = 2,
                                 showsHours: Bool = true) -> SystemFormatStyle.Timer {
        // The timer drops partial minutes; ending 59s late rounds up so it never reads 0 early.
        let end = target.addingTimeInterval(59)
        return .timer(
            countingDownIn: min(now, end.addingTimeInterval(-1))..<end,
            showsHours: showsHours,
            maxFieldCount: maxFieldCount,
            maxPrecision: .seconds(60)
        )
    }

    /// Canadian/British English shorten minutes to "35min"; US English to "35m" for the Island.
    static func compactCountdownLocale(_ locale: Locale) -> Locale {
        locale.language.languageCode?.identifier == "en" ? Locale(identifier: "en_US") : locale
    }

    /// Matches the server's `sessionPollingHasStarted` (departure - 30m).
    static let serverPollingLead: TimeInterval = 30 * 60
    /// Time for the server's first poll to land after it starts polling.
    static let serverHandoffGrace: TimeInterval = 5 * 60

    static func staleDate(departure: Date, arrival: Date, observedAt: Date?, now: Date = Date()) -> Date {
        // Until the server starts polling, nothing can refresh a backgrounded card, and the
        // timetable is the right answer that far out — don't flag it as stale.
        let serverHandoff = departure.addingTimeInterval(-serverPollingLead + serverHandoffGrace)
        if now < serverHandoff { return serverHandoff }
        guard let observedAt else { return now.addingTimeInterval(-1) }
        let expiry = observedAt.addingTimeInterval(freshnessInterval)
        let boundary = [departure, arrival].filter { $0 > now }.min() ?? expiry
        return min(expiry, boundary)
    }
}
