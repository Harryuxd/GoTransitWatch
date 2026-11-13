import SwiftUI
import UIKit

private struct ScheduleResumeModifier: ViewModifier {
    @State private var previouslyActiveAt = Date()
    @State private var wasBackgrounded = false
    @State private var isVisible = false
    let refresh: (Date, Date) -> Void

    // `scenePhase` is not reliably delivered to views inside tabs/sheets after a long
    // suspension, so app lifecycle comes from UIApplication notifications instead.
    func body(content: Content) -> some View {
        content
            .onDisappear {
                previouslyActiveAt = Date()
                isVisible = false
            }
            .onAppear {
                isVisible = true
                let now = Date()
                // Also refresh tabs/sheets revisited after they were hidden.
                if now.timeIntervalSince(previouslyActiveAt) > 60 {
                    refresh(previouslyActiveAt, now)
                }
                previouslyActiveAt = now
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
                guard isVisible else { return }
                previouslyActiveAt = Date()
                wasBackgrounded = true
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didBecomeActiveNotification)) { _ in
                guard isVisible, wasBackgrounded else { return }
                wasBackgrounded = false
                let now = Date()
                refresh(previouslyActiveAt, now)
                previouslyActiveAt = now
            }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in
                // Midnight (or a clock/time-zone change) while the board is open.
                guard isVisible, !wasBackgrounded else { return }
                let now = Date()
                refresh(previouslyActiveAt, now)
                previouslyActiveAt = now
            }
    }
}

extension View {
    func onScheduleResume(_ refresh: @escaping (Date, Date) -> Void) -> some View {
        modifier(ScheduleResumeModifier(refresh: refresh))
    }
}
