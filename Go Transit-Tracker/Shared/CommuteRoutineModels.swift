//
//  CommuteRoutineModels.swift
//  Go Transit-Tracker
//
//  Saved weekday commute patterns: route, departure time window, reminder lead,
//  and optional auto-track. Persisted for CommuteRoutineManager scheduling.
//  Riders pick a FROM→TO corridor plus a clock window (e.g. 7:00–8:30); we
//  remind once before the window and match today's trains inside that range.
//

import Foundation

/// Weekday commute automation — corridor + departure window, repeating on selected days.
struct CommuteRoutine: Codable, Identifiable, Hashable {
    let id: UUID
    var fromCode: String
    var toCode: String
    var lineCode: String?
    /// Inclusive start of the daily departure window (local wall clock).
    var windowStartHour: Int
    var windowStartMinute: Int
    /// Inclusive end of the daily departure window (local wall clock).
    var windowEndHour: Int
    var windowEndMinute: Int
    /// `Calendar.weekday` values (1 = Sunday … 7 = Saturday).
    var weekdays: Set<Int>
    var leadMinutes: Int
    var autoTrack: Bool
    var isEnabled: Bool

    init(
        id: UUID = UUID(),
        fromCode: String,
        toCode: String,
        lineCode: String? = nil,
        windowStartHour: Int,
        windowStartMinute: Int,
        windowEndHour: Int,
        windowEndMinute: Int,
        weekdays: Set<Int> = [2, 3, 4, 5, 6],
        leadMinutes: Int = 20,
        autoTrack: Bool = false,
        isEnabled: Bool = true
    ) {
        self.id = id
        self.fromCode = fromCode
        self.toCode = toCode
        self.lineCode = lineCode
        self.windowStartHour = windowStartHour
        self.windowStartMinute = windowStartMinute
        self.windowEndHour = windowEndHour
        self.windowEndMinute = windowEndMinute
        self.weekdays = weekdays
        self.leadMinutes = leadMinutes
        self.autoTrack = autoTrack
        self.isEnabled = isEnabled
    }

    private enum CodingKeys: String, CodingKey {
        case id, fromCode, toCode, lineCode
        case windowStartHour, windowStartMinute, windowEndHour, windowEndMinute
        /// Legacy single-target fields — migrated to a 60-minute window on decode.
        case targetHour, targetMinute
        case weekdays, leadMinutes, autoTrack, isEnabled
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        fromCode = try container.decode(String.self, forKey: .fromCode)
        toCode = try container.decode(String.self, forKey: .toCode)
        lineCode = try container.decodeIfPresent(String.self, forKey: .lineCode)
        weekdays = try container.decode(Set<Int>.self, forKey: .weekdays)
        leadMinutes = try container.decode(Int.self, forKey: .leadMinutes)
        autoTrack = try container.decode(Bool.self, forKey: .autoTrack)
        isEnabled = try container.decode(Bool.self, forKey: .isEnabled)

        if let startHour = try container.decodeIfPresent(Int.self, forKey: .windowStartHour),
           let startMinute = try container.decodeIfPresent(Int.self, forKey: .windowStartMinute),
           let endHour = try container.decodeIfPresent(Int.self, forKey: .windowEndHour),
           let endMinute = try container.decodeIfPresent(Int.self, forKey: .windowEndMinute) {
            windowStartHour = startHour
            windowStartMinute = startMinute
            windowEndHour = endHour
            windowEndMinute = endMinute
        } else {
            // Migrate older “usual departure” routines into a one-hour window.
            let targetHour = try container.decode(Int.self, forKey: .targetHour)
            let targetMinute = try container.decode(Int.self, forKey: .targetMinute)
            windowStartHour = targetHour
            windowStartMinute = targetMinute
            let startMinutes = targetHour * 60 + targetMinute
            let endMinutes = min(startMinutes + 60, 23 * 60 + 59)
            windowEndHour = endMinutes / 60
            windowEndMinute = endMinutes % 60
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(fromCode, forKey: .fromCode)
        try container.encode(toCode, forKey: .toCode)
        try container.encodeIfPresent(lineCode, forKey: .lineCode)
        try container.encode(windowStartHour, forKey: .windowStartHour)
        try container.encode(windowStartMinute, forKey: .windowStartMinute)
        try container.encode(windowEndHour, forKey: .windowEndHour)
        try container.encode(windowEndMinute, forKey: .windowEndMinute)
        try container.encode(weekdays, forKey: .weekdays)
        try container.encode(leadMinutes, forKey: .leadMinutes)
        try container.encode(autoTrack, forKey: .autoTrack)
        try container.encode(isEnabled, forKey: .isEnabled)
    }

    var routeLabel: String {
        let from = GOStation.station(forStopCode: fromCode)?.displayName ?? fromCode
        let to = GOStation.station(forStopCode: toCode)?.displayName ?? toCode
        return "\(from) → \(to)"
    }

    /// Start of the departure window on a given service day.
    func windowStartDate(on serviceDay: Date, calendar: Calendar = .current) -> Date? {
        date(on: serviceDay, hour: windowStartHour, minute: windowStartMinute, calendar: calendar)
    }

    /// End of the departure window on a given service day.
    func windowEndDate(on serviceDay: Date, calendar: Calendar = .current) -> Date? {
        date(on: serviceDay, hour: windowEndHour, minute: windowEndMinute, calendar: calendar)
    }

    /// When the repeating notification should fire (window start minus lead).
    func fireDate(on serviceDay: Date, calendar: Calendar = .current) -> Date? {
        guard let start = windowStartDate(on: serviceDay, calendar: calendar) else { return nil }
        return start.addingTimeInterval(-TimeInterval(leadMinutes * 60))
    }

    func fireTimeComponents(calendar: Calendar = .current) -> (hour: Int, minute: Int)? {
        let reference = calendar.startOfDay(for: Date())
        guard let fire = fireDate(on: reference, calendar: calendar) else { return nil }
        let parts = calendar.dateComponents([.hour, .minute], from: fire)
        guard let hour = parts.hour, let minute = parts.minute else { return nil }
        return (hour, minute)
    }

    func windowTimeLabel(using format: AppSettings.TimeFormat) -> String {
        let start = clockLabel(hour: windowStartHour, minute: windowStartMinute, using: format)
        let end = clockLabel(hour: windowEndHour, minute: windowEndMinute, using: format)
        return "\(start)–\(end)"
    }

    private func date(
        on serviceDay: Date,
        hour: Int,
        minute: Int,
        calendar: Calendar
    ) -> Date? {
        var components = calendar.dateComponents([.year, .month, .day], from: serviceDay)
        components.hour = hour
        components.minute = minute
        components.second = 0
        return calendar.date(from: components)
    }

    private func clockLabel(hour: Int, minute: Int, using format: AppSettings.TimeFormat) -> String {
        var components = DateComponents()
        components.hour = hour
        components.minute = minute
        let calendar = Calendar.current
        let date = calendar.date(from: components) ?? Date()
        return date.formattedTransitTime(using: format)
    }
}

/// Editor state shared by onboarding and Settings.
struct CommuteRoutineDraft: Equatable {
    var fromStation: GOStation
    var toStation: GOStation
    /// Local wall-clock start of the departure window.
    var windowStart: Date
    /// Local wall-clock end of the departure window (must be after start).
    var windowEnd: Date
    var weekdays: Set<Int>
    var leadMinutes: Int
    var autoTrack: Bool

    static var defaultWeekdays: Set<Int> { [2, 3, 4, 5, 6] }

    static func initial(from settings: AppSettings) -> CommuteRoutineDraft {
        let from = GOStation.station(forStopCode: settings.lastFromStopCode) ?? .union
        let to = GOStation.station(forStopCode: settings.lastToStopCode)
            ?? GOStation.station(forStopCode: "BR")
            ?? GOStation.bundled.first(where: { $0.stopCode != from.stopCode })
            ?? .union

        let calendar = Calendar.current
        var startComponents = DateComponents()
        startComponents.hour = 17
        startComponents.minute = 0
        let start = calendar.date(from: startComponents) ?? Date()

        var endComponents = DateComponents()
        endComponents.hour = 18
        endComponents.minute = 0
        let end = calendar.date(from: endComponents) ?? start.addingTimeInterval(3600)

        return CommuteRoutineDraft(
            fromStation: from,
            toStation: to,
            windowStart: start,
            windowEnd: end,
            weekdays: Self.defaultWeekdays,
            leadMinutes: 20,
            autoTrack: false
        )
    }

    /// Keeps end strictly after start when either side of the range changes.
    mutating func normalizeWindow(calendar: Calendar = .current) {
        if windowEnd <= windowStart {
            windowEnd = calendar.date(byAdding: .minute, value: 30, to: windowStart)
                ?? windowStart.addingTimeInterval(30 * 60)
        }
    }

    func makeRoutine(isEnabled: Bool) -> CommuteRoutine {
        var normalized = self
        normalized.normalizeWindow()

        let calendar = Calendar.current
        let startHour = calendar.component(.hour, from: normalized.windowStart)
        let startMinute = calendar.component(.minute, from: normalized.windowStart)
        let endHour = calendar.component(.hour, from: normalized.windowEnd)
        let endMinute = calendar.component(.minute, from: normalized.windowEnd)
        let shared = GORouteLineAlignment.sharedLines(between: fromStation, and: toStation)
        let sharedLine = GOLine.all.first(where: { shared.contains($0.code) })?.code

        return CommuteRoutine(
            fromCode: fromStation.stopCode,
            toCode: toStation.stopCode,
            lineCode: sharedLine,
            windowStartHour: startHour,
            windowStartMinute: startMinute,
            windowEndHour: endHour,
            windowEndMinute: endMinute,
            weekdays: weekdays,
            leadMinutes: leadMinutes,
            autoTrack: autoTrack,
            isEnabled: isEnabled
        )
    }
}

enum CommuteLeadMinutes: Int, CaseIterable, Identifiable {
    case fifteen = 15
    case twenty = 20
    case thirty = 30

    var id: Int { rawValue }

    var label: String { "\(rawValue) min" }
}

enum CommuteNotificationCategory {
    static let dailyCommute = "GO_COMMUTE_DAILY"
}

enum CommuteWeekday: Int, CaseIterable, Identifiable {
    case sunday = 1
    case monday = 2
    case tuesday = 3
    case wednesday = 4
    case thursday = 5
    case friday = 6
    case saturday = 7

    var id: Int { rawValue }

    var shortLabel: String {
        switch self {
        case .sunday: "S"
        case .monday: "M"
        case .tuesday: "T"
        case .wednesday: "W"
        case .thursday: "T"
        case .friday: "F"
        case .saturday: "S"
        }
    }

    var accessibilityLabel: String {
        switch self {
        case .sunday: "Sunday"
        case .monday: "Monday"
        case .tuesday: "Tuesday"
        case .wednesday: "Wednesday"
        case .thursday: "Thursday"
        case .friday: "Friday"
        case .saturday: "Saturday"
        }
    }
}

/// Result of resolving today's trip for a commute routine.
struct CommuteTripMatch {
    let trip: GoViewModel.GoTrip
    let payload: TripReminderPayload
    let deepLink: PendingTripDeepLink
}
