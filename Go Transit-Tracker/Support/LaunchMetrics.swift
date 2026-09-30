//
//  LaunchMetrics.swift
//  Go Transit-Tracker
//
//  Lightweight cold-launch timing. Splits launch into the two phases that matter
//  so we can tell where a slow launch actually goes:
//
//    • pre-main  — process creation → `App.init()`. This is dyld linking the
//      (unoptimized) Debug binary, LLDB attaching, and page-in from storage.
//      It dominates the FIRST launch right after Xcode installs a new build on a
//      device, and it is essentially zero for the same binary on later taps and
//      for optimized Release / TestFlight builds. App code cannot shrink it.
//    • init → first frame — our SwiftUI + singleton setup on the main thread.
//      This is the part we can actually optimize.
//
//  Emits an `os_signpost` interval ("Launch") for Instruments and two `DiagLog`
//  lifecycle lines (visible in Settings → Diagnostics and the pasteable export).
//

import Foundation
import Darwin
import os

@MainActor
enum LaunchMetrics {
    private static let signposter = OSSignposter(
        subsystem: "ca.gotrainwatch.launch",
        category: "Launch"
    )
    private static var interval: OSSignpostIntervalState?
    private static var initStart: Date?
    private static var didLogFirstFrame = false

    /// Call as the very first line of `App.init()`.
    static func markInit() {
        let now = Date()
        initStart = now
        interval = signposter.beginInterval("Launch")

        if let preMain = preMainInterval(now: now) {
            DiagLog.lifecycle("Launch phase: pre-main (dyld/attach/page-in)", detail: [
                "preMain_ms": Self.ms(preMain),
                "note": "Debug first-install cost; ~0 on relaunch & Release"
            ])
        }
    }

    /// Call once the first real frame is on screen (root view `.onAppear`).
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
