//
//  LaunchMetrics.swift
//  Go Transit-Tracker
//
//  Measures process start, root appearance, and the first populated departure board.
//  Loader/debugger overhead varies by build and device; compare Release on device.

import Foundation
import Darwin
import os

@MainActor
enum LaunchMetrics {
    private static let signposter = OSSignposter(
        subsystem: "com.harryuxd.gotransittracker.launch",
        category: "Launch"
    )
    private static var interval: OSSignpostIntervalState?
    private static var initStart: Date?
    private static var didLogFirstFrame = false
    private static var didLogDepartures = false

    /// Call as the very first line of `App.init()`.
    static func markInit() {
        let now = Date()
        initStart = now
        interval = signposter.beginInterval("Launch")

        if let preMain = preMainInterval(now: now) {
            DiagLog.lifecycle("Launch phase: pre-main (dyld/attach/page-in)", detail: [
                "preMain_ms": Self.ms(preMain),
                "note": "Process start to App.init; compare Release on device"
            ])
        }
    }

    /// Call once the root appears; this may still be a loading placeholder.
    static func markFirstFrame(_ phase: String) {
        guard !didLogFirstFrame else { return }
        didLogFirstFrame = true

        if let initStart {
            DiagLog.lifecycle("Launch phase: App.init → first frame", detail: [
                "initToFrame_ms": Self.ms(Date().timeIntervalSince(initStart)),
                "phase": phase
            ])
        }
        if let current = interval {
            signposter.endInterval("Launch", current)
            interval = nil
        }
    }

    static func markDeparturesVisible() {
        guard !didLogDepartures, let initStart else { return }
        didLogDepartures = true
        DiagLog.lifecycle("Launch phase: App.init → departures visible", detail: [
            "initToDepartures_ms": ms(Date().timeIntervalSince(initStart))
        ])
    }

    // MARK: - Pre-main measurement

    /// Seconds between process creation (fork/exec) and `now`, via `sysctl`
    /// `KERN_PROC`. Returns `nil` if the query fails.
    private static func preMainInterval(now: Date) -> TimeInterval? {
        guard let started = processStartDate() else { return nil }
        return max(0, now.timeIntervalSince(started))
    }

    private static func processStartDate() -> Date? {
        var info = kinfo_proc()
        var size = MemoryLayout<kinfo_proc>.stride
        var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        let status = mib.withUnsafeMutableBufferPointer { ptr -> Int32 in
            sysctl(ptr.baseAddress, u_int(ptr.count), &info, &size, nil, 0)
        }
        guard status == 0 else { return nil }
        let start = info.kp_proc.p_starttime
        let seconds = TimeInterval(start.tv_sec) + TimeInterval(start.tv_usec) / 1_000_000
        guard seconds > 0 else { return nil }
        return Date(timeIntervalSince1970: seconds)
    }

    private static func ms(_ seconds: TimeInterval) -> String {
        String(format: "%.0f", seconds * 1000)
    }
}
