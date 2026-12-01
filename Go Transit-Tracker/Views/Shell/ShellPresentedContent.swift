//
//  ShellPresentedContent.swift
//  Go Transit-Tracker
//
//  Sheets build their whole content in the frame the slide-up starts, so a
//  heavy body, `@StateObject` init or synchronous `.task` prelude stalls the
//  presentation. This gate shows a cheap skeleton for that frame and mounts
//  the real content once the sheet is moving — the overlay sibling of
//  `ShellDeferredTabContent`.
//

import SwiftUI
import os

struct ShellPresentedContent<Content: View, Placeholder: View>: View {
    private let delay: Duration
    private let signpostName: StaticString?
    private let content: () -> Content
    private let placeholder: () -> Placeholder

    @State private var didMount = false

    init(
        delay: Duration = .milliseconds(70),
        signpost signpostName: StaticString? = nil,
        @ViewBuilder content: @escaping () -> Content,
        @ViewBuilder placeholder: @escaping () -> Placeholder
    ) {
        self.delay = delay
        self.signpostName = signpostName
        self.content = content
        self.placeholder = placeholder
    }

    var body: some View {
        ZStack {
            if didMount {
                content()
                    .transition(.opacity)
            } else {
                placeholder()
                    .transition(.opacity)
                    .allowsHitTesting(false)
            }
        }
        .task {
            guard !didMount else { return }
            let interval = signpostName.map { ShellOpenSignpost.begin($0) }
            // Let the placeholder reach the screen and the sheet start moving
            // before the real content's body and loaders run.
            await Task.yield()
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            withAnimation(.easeInOut(duration: 0.28)) { didMount = true }
            if let interval { ShellOpenSignpost.end(interval) }
        }
    }
}

extension ShellPresentedContent where Placeholder == ShellSheetSkeleton {
    init(
        delay: Duration = .milliseconds(70),
        signpost signpostName: StaticString? = nil,
        rows: Int = 6,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.init(delay: delay, signpost: signpostName, content: content) {
            ShellSheetSkeleton(rows: rows)
        }
    }
}

/// Generic sheet placeholder: a title bar and grouped rows on the sheet
/// background, shimmering until the real content mounts.
struct ShellSheetSkeleton: View {
    var rows: Int = 6
    var showsHeader: Bool = true

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            if showsHeader {
                HStack {
                    ShellSkeleton.block(width: 128, height: 24, cornerRadius: 7)
                    Spacer()
                    ShellSkeleton.capsule(width: 32, height: 32)
                }
                .padding(.top, 22)
            }
            VStack(alignment: .leading, spacing: 0) {
                ForEach(0..<rows, id: \.self) { index in
                    HStack(spacing: 12) {
                        ShellSkeleton.block(width: 30, height: 30, cornerRadius: 8)
                        VStack(alignment: .leading, spacing: 7) {
                            ShellSkeleton.block(width: index.isMultiple(of: 2) ? 168 : 132, height: 14)
                            ShellSkeleton.block(width: index.isMultiple(of: 3) ? 96 : 120, height: 10, cornerRadius: 4)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.vertical, 12)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, ShellTheme.horizontalPadding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(ShellTheme.sheetBackground)
        .shimmering()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading")
    }
}

/// Signpost intervals for "tap → content mounted", visible in Instruments'
/// Points of Interest track.
enum ShellOpenSignpost {
    nonisolated static let signposter = OSSignposter(subsystem: "ca.gotransitwatch.perf", category: .pointsOfInterest)

    nonisolated static func begin(_ name: StaticString) -> (StaticString, OSSignpostIntervalState) {
        (name, signposter.beginInterval(name, id: signposter.makeSignpostID()))
    }

    nonisolated static func end(_ interval: (StaticString, OSSignpostIntervalState)) {
        signposter.endInterval(interval.0, interval.1)
    }

    nonisolated static func event(_ name: StaticString) {
        signposter.emitEvent(name)
    }

    /// Gear tap → Settings root on screen. Begun from the navigation model so
    /// every gear site is covered; ended by the Settings root's first appear.
    private static var settingsOpen: (StaticString, OSSignpostIntervalState)?

    static func beginSettingsOpen() {
        if let settingsOpen { end(settingsOpen) }
        settingsOpen = begin("open.settings")
    }

    static func endSettingsOpen() {
        guard let settingsOpen else { return }
        end(settingsOpen)
        self.settingsOpen = nil
    }

    /// Row tap → Trip Details on screen ("open.tripDetail").
    private static var tripOpen: (StaticString, OSSignpostIntervalState)?

    static func beginTripOpen() {
        if let tripOpen {
            end(tripOpen)
        } else {
            AppAnalytics.beginReplayQuietPeriod()
        }
        tripOpen = begin("open.tripDetail")
    }

    static func endTripOpen() {
        guard let tripOpen else { return }
        end(tripOpen)
        self.tripOpen = nil
        AppAnalytics.endReplayQuietPeriod()
    }

    /// Times one async phase of a search (search.journey, search.raptor, …).
    nonisolated static func measure<T>(_ name: StaticString, _ body: () async throws -> T) async rethrows -> T {
        let interval = begin(name)
        defer { end(interval) }
        return try await body()
    }
}
