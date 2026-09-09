//
//  CommuteRoutineManager.swift
//  Go Transit-Tracker
//
//  Persists weekday commute routines, schedules repeating local notifications
//  before each departure window, resolves today's matching trip in-range, and
//  optionally starts reminders or tracking.
//

import Foundation
import Combine
import UserNotifications

@MainActor
final class CommuteRoutineManager: ObservableObject {
    static let shared = CommuteRoutineManager()

    @Published private(set) var routines: [CommuteRoutine] = []
    @Published var pendingTripDeepLink: PendingTripDeepLink?
    @Published var pendingRouteCodes: (from: String, to: String)?
    @Published var showNoMatchAlert = false
    @Published private(set) var navigationTick = UUID()

    private let defaults: UserDefaults
    private let center = UNUserNotificationCenter.current()
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()
    private var lastProcessedDayByRoutineID: [String: Date] = [:]

    private init(defaults: UserDefaults? = nil) {
        self.defaults = defaults ?? SharedDefaults.userDefaults()
        loadRoutines()
        loadProcessState()
    }

    static func registerNotificationCategories() {
        ReminderManager.registerNotificationCategories()
    }

    // MARK: - CRUD

    func upsertRoutine(_ routine: CommuteRoutine) async {
        if let index = routines.firstIndex(where: { $0.id == routine.id }) {
            routines[index] = routine
        } else {
            // MVP: one routine — replace any existing entry.
            routines = [routine]
        }
        saveRoutines()
        await rescheduleAll()
    }

    func removeRoutine(id: UUID) async {
        routines.removeAll { $0.id == id }
        lastProcessedDayByRoutineID.removeValue(forKey: id.uuidString)
        saveRoutines()
        saveProcessState()
        await cancelNotifications(for: id)
    }

    func setEnabled(_ enabled: Bool, for routineID: UUID) async throws {
        guard let index = routines.firstIndex(where: { $0.id == routineID }) else { return }
        if enabled {
            guard EntitlementManager.shared.hasAccess(to: .reminders) else {
                throw CommuteRoutineError.premiumRequired
            }
        }
        routines[index].isEnabled = enabled
        saveRoutines()
        await rescheduleAll()
    }

    func saveFromDraft(_ draft: CommuteRoutineDraft, enableIfPro: Bool) async {
        let isEnabled = enableIfPro && EntitlementManager.shared.hasAccess(to: .reminders)
        let routine = draft.makeRoutine(isEnabled: isEnabled)
        await upsertRoutine(routine)

        AppSettings.shared.lastFromStopCode = draft.fromStation.stopCode
        AppSettings.shared.lastToStopCode = draft.toStation.stopCode
        SharedDefaults.seedWidgetRouteIfNeeded(
            from: draft.fromStation.stopCode,
            to: draft.toStation.stopCode
        )
    }

    // MARK: - Notifications

    func rescheduleAll() async {
        let pending = await center.pendingNotificationRequests()
        let commuteIDs = pending
            .map(\.identifier)
            .filter { $0.hasPrefix("commute.") }
        center.removePendingNotificationRequests(withIdentifiers: commuteIDs)

        guard EntitlementManager.shared.hasAccess(to: .reminders) else { return }

        for routine in routines where routine.isEnabled {
            await scheduleNotifications(for: routine)
        }
    }

    private func scheduleNotifications(for routine: CommuteRoutine) async {
        guard let fireTime = routine.fireTimeComponents() else { return }

        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized
            || settings.authorizationStatus == .provisional
            || settings.authorizationStatus == .ephemeral else {
            return
        }

        for weekday in routine.weekdays.sorted() {
            var components = DateComponents()
            components.weekday = weekday
            components.hour = fireTime.hour
            components.minute = fireTime.minute

            let content = UNMutableNotificationContent()
            content.title = "Your commute window"
            content.body = "\(routine.routeLabel) · trains \(routine.windowTimeLabel(using: AppSettings.shared.timeFormat))"
            content.sound = .default
            content.categoryIdentifier = CommuteNotificationCategory.dailyCommute
            content.interruptionLevel = .timeSensitive
            content.relevanceScore = 0.9
            content.userInfo = [
                "routineID": routine.id.uuidString,
                "fromCode": routine.fromCode,
                "toCode": routine.toCode,
            ]

            let identifier = notificationIdentifier(routineID: routine.id, weekday: weekday)
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: true)
            let request = UNNotificationRequest(identifier: identifier, content: content, trigger: trigger)
            try? await center.add(request)
        }
    }

    private func cancelNotifications(for routineID: UUID) async {
        let identifiers = CommuteWeekday.allCases.map {
            notificationIdentifier(routineID: routineID, weekday: $0.rawValue)
        }
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    private func notificationIdentifier(routineID: UUID, weekday: Int) -> String {
        "commute.\(routineID.uuidString).\(weekday)"
    }

    // MARK: - Processing

    func handleNotificationResponse(routineID: UUID) async {
        await processDueRoutines(forceRoutineID: routineID)
    }

    func processDueRoutines(forceRoutineID: UUID? = nil) async {
        guard !routines.isEmpty else { return }

        let calendar = Calendar.current
        let now = Date()
        let today = calendar.startOfDay(for: now)
        let weekday = calendar.component(.weekday, from: now)

        for routine in routines where routine.isEnabled {
            if let forceRoutineID, routine.id != forceRoutineID { continue }
            guard routine.weekdays.contains(weekday) else { continue }
            if !isWithinProcessingWindow(routine: routine, now: now, calendar: calendar),
               forceRoutineID == nil {
                continue
            }

            let processKey = routine.id.uuidString
            if forceRoutineID == nil,
               let lastDay = lastProcessedDayByRoutineID[processKey],
               calendar.isDate(lastDay, inSameDayAs: today) {
                continue
            }

            guard EntitlementManager.shared.hasAccess(to: .reminders) else {
                if forceRoutineID != nil {
                    pendingRouteCodes = (routine.fromCode, routine.toCode)
                    navigationTick = UUID()
                }
                continue
            }

            if let match = await CommuteTripMatcher.match(routine: routine, serviceDate: today) {
                lastProcessedDayByRoutineID[processKey] = today
                saveProcessState()
                await applyMatch(match, routine: routine)
            } else if forceRoutineID != nil {
                pendingRouteCodes = (routine.fromCode, routine.toCode)
                showNoMatchAlert = true
                navigationTick = UUID()
            }
        }
    }

    private func applyMatch(_ match: CommuteTripMatch, routine: CommuteRoutine) async {
        pendingTripDeepLink = match.deepLink
        navigationTick = UUID()

        if routine.autoTrack, EntitlementManager.shared.hasAccess(to: .tracking) {
            if !TrainTrackingManager.shared.isSaved(tripID: match.payload.id) {
                do {
                    try await TrainTrackingManager.shared.toggleTracking(for: match.payload)
                } catch {
                    #if DEBUG
                    print("[CommuteRoutineManager] Auto-track failed: \(error.localizedDescription)")
                    #endif
                }
            }
        } else if EntitlementManager.shared.hasAccess(to: .reminders) {
            let minutesUntilDeparture = max(
                1,
                Int(ceil(match.trip.departDate.timeIntervalSinceNow / 60))
            )
            let lead = ReminderLeadTime.custom(min(minutesUntilDeparture, routine.leadMinutes))
            do {
                _ = try await ReminderManager.shared.scheduleReminder(for: match.payload, leadTime: lead)
            } catch {
                #if DEBUG
                print("[CommuteRoutineManager] Reminder schedule failed: \(error.localizedDescription)")
                #endif
            }
        }
    }

    private func isWithinProcessingWindow(
        routine: CommuteRoutine,
        now: Date,
        calendar: Calendar
    ) -> Bool {
        let serviceDay = calendar.startOfDay(for: now)
        guard let fire = routine.fireDate(on: serviceDay, calendar: calendar),
              let windowEnd = routine.windowEndDate(on: serviceDay, calendar: calendar) else {
            return false
        }
        // Allow a short grace after the window so a late open still resolves a train.
        let end = windowEnd.addingTimeInterval(45 * 60)
        return now >= fire && now <= end
    }

    func consumePendingTripDeepLink() -> PendingTripDeepLink? {
        let value = pendingTripDeepLink
        pendingTripDeepLink = nil
        return value
    }

    func consumePendingRouteCodes() -> (from: String, to: String)? {
        let value = pendingRouteCodes
        pendingRouteCodes = nil
        return value
    }

    // MARK: - Persistence

    private func loadRoutines() {
        guard let data = defaults.data(forKey: SharedDefaults.commuteRoutinesKey),
              let decoded = try? decoder.decode([CommuteRoutine].self, from: data) else {
            routines = []
            return
        }
        routines = decoded
    }

    private func saveRoutines() {
        guard let data = try? encoder.encode(routines) else { return }
        defaults.set(data, forKey: SharedDefaults.commuteRoutinesKey)
    }

    private func loadProcessState() {
        guard let data = defaults.data(forKey: SharedDefaults.commuteLastProcessedKey),
              let decoded = try? decoder.decode([String: Date].self, from: data) else {
            lastProcessedDayByRoutineID = [:]
            return
        }
        lastProcessedDayByRoutineID = decoded
    }

    private func saveProcessState() {
        guard let data = try? encoder.encode(lastProcessedDayByRoutineID) else { return }
        defaults.set(data, forKey: SharedDefaults.commuteLastProcessedKey)
    }
}

enum CommuteRoutineError: LocalizedError {
    case premiumRequired

    var errorDescription: String? {
        switch self {
        case .premiumRequired:
            return "GO Rider Pro is required for commute reminders."
        }
    }
}
