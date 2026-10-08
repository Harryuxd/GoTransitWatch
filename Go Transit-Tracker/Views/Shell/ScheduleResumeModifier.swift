import SwiftUI

private struct ScheduleResumeModifier: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase
    @State private var previouslyActiveAt = Date()
    @State private var wasBackgrounded = false
    @State private var isVisible = false
    let refresh: (Date, Date) -> Void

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
            .onChange(of: scenePhase) { _, phase in
                guard isVisible else { return }
                if phase == .background {
                    previouslyActiveAt = Date()
                    wasBackgrounded = true
                } else if phase == .active, wasBackgrounded {
                    wasBackgrounded = false
                    let now = Date()
                    refresh(previouslyActiveAt, now)
                    previouslyActiveAt = now
                }
            }
    }
}

extension View {
    func onScheduleResume(_ refresh: @escaping (Date, Date) -> Void) -> some View {
        modifier(ScheduleResumeModifier(refresh: refresh))
    }
}
