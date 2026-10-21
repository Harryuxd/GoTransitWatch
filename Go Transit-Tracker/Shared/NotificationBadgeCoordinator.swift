import Foundation
@preconcurrency import UserNotifications
import Darwin

/// Shared by the app and notification extension. Scheduled badges follow delivery
/// order; incoming pushes recalculate that order while the app is closed.
actor NotificationBadgeCoordinator {
    static let shared = NotificationBadgeCoordinator()
    private let center = UNUserNotificationCenter.current()
    private var tail: Task<Void, Never>?

    struct Ledger: Codable {
        var readAt: Date = .distantPast
        var reserved = Set<String>()
        var seen = Set<String>()
    }

    /// iOS kills a suspended process that still holds a lock on a file in the shared App
    /// Group container (0xdead10cc). Badge updates often start as the app backgrounds,
    /// so hold a background assertion until the ledger lock is released.
    nonisolated static func updateLedger(_ change: @escaping (inout Ledger) -> Void) -> Ledger {
        let gate = NSLock()
        var started = false
        var result: Ledger?
        let finished = DispatchSemaphore(value: 0)
        ProcessInfo.processInfo.performExpiringActivity(withReason: "Update notification badge ledger") { _ in
            // Called a second time (expired) if time runs out mid-update; the first call
            // owns the work. Without an assertion at all, still run once rather than hang.
            gate.lock()
            if started { gate.unlock(); return }
            started = true
            gate.unlock()
            result = lockedUpdateLedger(change)
            finished.signal()
        }
        finished.wait()
        return result ?? Ledger()
    }

    nonisolated private static func lockedUpdateLedger(_ change: (inout Ledger) -> Void) -> Ledger {
        let directory = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.com.harryuxd.gotransittracker")
            ?? FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("notification-badge.json")
        let descriptor = open(directory.appendingPathComponent("notification-badge.lock").path, O_CREAT | O_RDWR, S_IRUSR | S_IWUSR)
        if descriptor >= 0 { _ = flock(descriptor, LOCK_EX) }
        defer { if descriptor >= 0 { _ = flock(descriptor, LOCK_UN); close(descriptor) } }
        var state = (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(Ledger.self, from: $0) } ?? Ledger()
        change(&state)
        if let data = try? JSONEncoder().encode(state) { try? data.write(to: url, options: .atomic) }
        return state
    }

    nonisolated static func markSeen(_ identifier: String) {
        _ = updateLedger { $0.seen.insert(identifier); $0.reserved.remove(identifier) }
    }

    func add(_ request: UNNotificationRequest) async throws {
        let previous = tail
        let work = Task {
            await previous?.value
            let content = request.content.mutableCopy() as! UNMutableNotificationContent
            if request.trigger == nil {
                let count = await self.unreadCount(reserving: request.identifier)
                content.badge = NSNumber(value: count)
            }
            do {
                try await self.center.add(UNNotificationRequest(identifier: request.identifier, content: content, trigger: request.trigger))
                await self.resequencePending()
            } catch {
                _ = Self.updateLedger { $0.reserved.remove(request.identifier) }
                throw error
            }
        }
        tail = Task { _ = try? await work.value }
        try await work.value
    }

    nonisolated func add(_ request: UNNotificationRequest, completion: @escaping @MainActor @Sendable (Error?) -> Void) {
        Task { do { try await add(request); await completion(nil) } catch { await completion(error) } }
    }

    nonisolated func removePendingNotificationRequests(withIdentifiers identifiers: [String]) {
        UNUserNotificationCenter.current().removePendingNotificationRequests(withIdentifiers: identifiers)
        _ = Self.updateLedger { state in state.reserved.subtract(identifiers) }
        Task { await refreshPending() }
    }

    func refreshPending() async {
        let previous = tail
        let work = Task { await previous?.value; await self.resequencePending() }
        tail = work
        await work.value
    }

    func clearOnOpen() async {
        _ = Self.updateLedger { $0 = Ledger(readAt: Date()) }
        try? await center.setBadgeCount(0)
        await refreshPending()
    }

    func prepareRemote(_ request: UNNotificationRequest) async -> UNNotificationContent {
        let previous = tail
        let work = Task {
            await previous?.value
            let content = request.content.mutableCopy() as! UNMutableNotificationContent
            content.badge = NSNumber(value: await self.unreadCount(reserving: request.identifier))
            await self.resequencePending()
            return content as UNNotificationContent
        }
        tail = Task { _ = await work.value }
        return await work.value
    }

    private func unreadCount(reserving identifier: String? = nil) async -> Int {
        let delivered = await center.deliveredNotifications()
        let state = Self.updateLedger { state in
            for item in delivered where item.date > state.readAt && !state.seen.contains(item.request.identifier) {
                state.reserved.insert(item.request.identifier)
            }
            if let identifier, !state.seen.contains(identifier) { state.reserved.insert(identifier) }
        }
        return state.reserved.count
    }

    private func resequencePending() async {
        let count = await unreadCount()
        let pending = await center.pendingNotificationRequests()
        let dated = pending.compactMap { request -> (UNNotificationRequest, Date)? in
            let date: Date?
            switch request.trigger {
            case let trigger as UNCalendarNotificationTrigger: date = trigger.nextTriggerDate()
            case let trigger as UNTimeIntervalNotificationTrigger: date = trigger.nextTriggerDate()
            default: date = nil
            }
            guard let date, request.content.badge != nil else { return nil }
            return (request, date)
        }.sorted { $0.1 == $1.1 ? $0.0.identifier < $1.0.identifier : $0.1 < $1.1 }
        for (index, entry) in dated.enumerated() {
            let badge = NSNumber(value: count + index + 1)
            guard entry.0.content.badge != badge else { continue }
            let content = entry.0.content.mutableCopy() as! UNMutableNotificationContent
            content.badge = badge
            // Replacing an interval request would restart its countdown. Preserve
            // the original delivery date when refreshing its badge.
            let trigger: UNNotificationTrigger?
            if let interval = entry.0.trigger as? UNTimeIntervalNotificationTrigger, !interval.repeats {
                trigger = UNCalendarNotificationTrigger(dateMatching: Calendar.current.dateComponents(
                    [.year, .month, .day, .hour, .minute, .second], from: entry.1), repeats: false)
            } else {
                trigger = entry.0.trigger
            }
            try? await center.add(UNNotificationRequest(identifier: entry.0.identifier, content: content, trigger: trigger))
        }
    }
}
