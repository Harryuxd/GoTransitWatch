import SwiftUI

struct ShimmerModifier: ViewModifier {
    let active: Bool
    let duration: Double
    let bounce: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var phase: CGFloat = -1

    func body(content: Content) -> some View {
        if !active || reduceMotion {
            content
        } else {
            content
                .overlay {
                    GeometryReader { proxy in
                        let width = proxy.size.width
                        let height = proxy.size.height

                        LinearGradient(
                            colors: [
                                .clear,
                                Color.white.opacity(0.42),
                                .clear
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        .frame(width: width * 0.8, height: height * 1.6)
                        .rotationEffect(.degrees(18))
                        .offset(x: phase * width * 1.9, y: 0)
                    }
                    .allowsHitTesting(false)
                }
                .mask(content)
                .onAppear {
                    phase = -1
                    withAnimation(
                        .linear(duration: duration)
                        .repeatForever(autoreverses: bounce)
                    ) {
                        phase = 1
                    }
                }
        }
    }
}

extension View {
    func shimmering(active: Bool = true, duration: Double = 1.35, bounce: Bool = false) -> some View {
        modifier(ShimmerModifier(active: active, duration: duration, bounce: bounce))
    }
}
