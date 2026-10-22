import SwiftUI

struct ShimmerModifier: ViewModifier {
    let active: Bool
    let duration: Double
    let bounce: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if !active || reduceMotion {
            content
        } else {
            content
                .overlay {
                    // Driven by the display clock rather than a repeatForever animation
                    // started in onAppear: skeletons that appear inside another
                    // transaction (step transitions, list inserts) lost that animation
                    // and sat still. The shared clock also keeps every row in step.
                    TimelineView(.animation) { timeline in
                        GeometryReader { proxy in
                            let width = proxy.size.width
                            let height = proxy.size.height

                            LinearGradient(
                                colors: [
                                    .clear,
                                    Color.paper.opacity(0.24),
                                    .clear
                                ],
                                startPoint: .topLeading,
                                endPoint: .bottomTrailing
                            )
                            .frame(width: width * 0.8, height: height * 1.6)
                            .rotationEffect(.degrees(18))
                            .offset(x: phase(at: timeline.date) * width * 1.9, y: 0)
                        }
                    }
                    .allowsHitTesting(false)
                }
                .mask(content)
        }
    }

    /// Sweeps -1 → 1 every `duration`, or back and forth when bouncing.
    private func phase(at date: Date) -> CGFloat {
        let seconds = date.timeIntervalSinceReferenceDate
        if bounce {
            let progress = seconds.truncatingRemainder(dividingBy: duration * 2) / duration
            return CGFloat(progress <= 1 ? progress * 2 - 1 : 3 - progress * 2)
        }
        return CGFloat(seconds.truncatingRemainder(dividingBy: duration) / duration * 2 - 1)
    }
}

extension View {
    func shimmering(active: Bool = true, duration: Double = 1.35, bounce: Bool = false) -> some View {
        modifier(ShimmerModifier(active: active, duration: duration, bounce: bounce))
    }
}
