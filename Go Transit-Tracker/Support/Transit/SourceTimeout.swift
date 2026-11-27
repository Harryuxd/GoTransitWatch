//
//  SourceTimeout.swift
//  Go Transit-Tracker
//
//  The search's per-source time budget: no single slow source holds the board.
//

import Foundation

nonisolated enum SourceTimeout {
    /// How long one search source may take before the search stops waiting for it.
    static let searchBudget: Duration = .seconds(12)

    /// Runs `operation` and returns its value, or nil once `limit` passes.
    ///
    /// The caller is released at the deadline even when the operation ignores
    /// cancellation (a shared GTFS parse, a stuck request); the operation is
    /// cancelled and its late result discarded. Cancelling the caller cancels it too.
    static func run<T: Sendable>(
        _ limit: Duration,
        _ operation: @escaping @Sendable () async -> T
    ) async -> T? {
        let race = Race<T>()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (continuation: CheckedContinuation<T?, Never>) in
                race.start(continuation)
                let work = Task {
                    let value = await operation()
                    race.finish(value)
                }
                let timer = Task {
                    try? await Task.sleep(for: limit)
                    race.finish(nil)
                }
                race.track(work, timer)
            }
        } onCancel: {
            race.finish(nil)
        }
    }

    /// Resumes the continuation once, with whichever side finishes first.
    private final class Race<T: Sendable>: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<T?, Never>?
        private var tasks: [Task<Void, Never>] = []
        private var finished = false

        func start(_ continuation: CheckedContinuation<T?, Never>) {
            // Cancelled before it started: resume at once.
            let alreadyFinished = lock.withLock { () -> Bool in
                if !finished { self.continuation = continuation }
                return finished
            }
            if alreadyFinished { continuation.resume(returning: nil) }
        }

        func track(_ tasks: Task<Void, Never>...) {
            let cancelNow = lock.withLock { () -> Bool in
                self.tasks = tasks
                return finished
            }
            if cancelNow { tasks.forEach { $0.cancel() } }
        }

        func finish(_ value: T?) {
            let (continuation, tasks) = lock.withLock { () -> (CheckedContinuation<T?, Never>?, [Task<Void, Never>]) in
                guard !finished else { return (nil, []) }
                finished = true
                defer { self.continuation = nil }
                return (self.continuation, self.tasks)
            }
            guard let continuation else { return }
            tasks.forEach { $0.cancel() }
            continuation.resume(returning: value)
        }
    }
}
