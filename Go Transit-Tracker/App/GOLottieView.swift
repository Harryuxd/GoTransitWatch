//
//  GOLottieView.swift
//  Go Transit-Tracker
//
//  Lightweight SwiftUI wrapper around Lottie's animation view, plus the
//  branded GO splash/loading animation used on the launch screen and for
//  long-running loading states.
//

import SwiftUI
import Lottie

/// Renders a bundled Lottie animation (Bodymovin JSON) inside SwiftUI.
struct GOLottieView: UIViewRepresentable {
    /// Name of the JSON file in the main bundle (without the `.json` extension).
    let name: String
    var loopMode: LottieLoopMode = .loop
    var contentMode: UIView.ContentMode = .scaleAspectFill
    var speed: CGFloat = 1
    /// Speeds the animation up (never slows it) so one pass fits in this many seconds.
    var maxDuration: TimeInterval? = nil
    var onCompletion: ((Bool) -> Void)? = nil

    private func effectiveSpeed(for view: LottieAnimationView) -> CGFloat {
        guard let maxDuration, maxDuration > 0,
              let duration = view.animation?.duration, duration > maxDuration else { return speed }
        return max(speed, CGFloat(duration / maxDuration))
    }

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = UIColor(named: "SplashBackground")
        container.clipsToBounds = true

        let animationView = LottieAnimationView(
            name: name,
            configuration: LottieConfiguration(renderingEngine: .coreAnimation)
        )
        animationView.backgroundColor = .clear
        animationView.translatesAutoresizingMaskIntoConstraints = false
        animationView.contentMode = contentMode
        animationView.loopMode = loopMode
        animationView.animationSpeed = effectiveSpeed(for: animationView)
        animationView.backgroundBehavior = .pauseAndRestore
        context.coordinator.onCompletion = onCompletion
        context.coordinator.play(animationView)

        container.addSubview(animationView)
        NSLayoutConstraint.activate([
            animationView.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            animationView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            animationView.topAnchor.constraint(equalTo: container.topAnchor),
            animationView.bottomAnchor.constraint(equalTo: container.bottomAnchor)
        ])

        context.coordinator.animationView = animationView
        return container
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        guard let animationView = context.coordinator.animationView else { return }
        context.coordinator.onCompletion = onCompletion
        if animationView.contentMode != contentMode { animationView.contentMode = contentMode }
        // Lottie rebuilds the in-flight animation on every loopMode/animationSpeed
        // assignment, even an unchanged one, which visibly restarts it. SwiftUI calls
        // this on every parent update, so only assign real changes.
        if animationView.loopMode != loopMode { animationView.loopMode = loopMode }
        let speed = effectiveSpeed(for: animationView)
        if animationView.animationSpeed != speed { animationView.animationSpeed = speed }
        // A play-once animation must never start over; looping ones resume if stopped.
        if loopMode != .playOnce, !animationView.isAnimationPlaying, !context.coordinator.didFinish {
            context.coordinator.play(animationView)
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var animationView: LottieAnimationView?
        var onCompletion: ((Bool) -> Void)?
        var didFinish = false

        func play(_ view: LottieAnimationView) {
            view.play { [weak self] finished in
                guard let self else { return }
                self.didFinish = finished
                self.onCompletion?(finished)
            }
        }
    }
}

extension GOLottieView {
    /// Filename (in the app bundle) of the branded GO splash/hero animation.
    static let splashAnimationName = "GOSplashAnimation"
    /// iPhone Duo outer display (closed), authored at 466x678.
    static let duoClosedSplashAnimationName = "GOSplashAnimationDuoClosed"
    /// iPhone Duo inner display (open, landscape), authored at 890x626.
    static let duoOpenSplashAnimationName = "GOSplashAnimationDuoOpen"
    /// iPhone Duo inner display (open, portrait), authored at 626x890.
    static let duoOpenPortraitSplashAnimationName = "GOSplashAnimationDuoOpenPortrait"
}

// MARK: - Splash wordmark (SF Compact Rounded Black — matches Lottie / Figma)

enum GOSplashWordmarkTypography {
    /// Matches the Lottie's baked wordmark fill (`fc = [0.357, 0.584, 0.341]`, i.e. #5B9557).
    /// lottie-ios draws fills without color management (device RGB), so on wide-gamut (P3)
    /// displays the animation's green reads more vivid than the same hex drawn as sRGB —
    /// making a plain `Color(hex:)` overlay look washed-out next to the animation. Planting
    /// the Lottie's exact components in Display P3 makes the SwiftUI wordmark match it.
    static let color = Color(.displayP3, red: 0.35686275, green: 0.58431375, blue: 0.34117648, opacity: 1)
    /// Lottie / Figma wordmark size.
    static let pointSize: CGFloat = 64

    /// System **SF Compact Rounded Black** (same family as the animation JSON).
    static func uiFont(size: CGFloat = pointSize) -> UIFont {
        let candidates = [
            "SFCompactRounded-Black",
            "SFProRounded-Black",
            "SFProRounded-Heavy"
        ]
        for name in candidates {
            if let font = UIFont(name: name, size: size) {
                return font
            }
        }
        let system = UIFont.systemFont(ofSize: size, weight: .black)
        if let rounded = system.fontDescriptor.withDesign(.rounded) {
            return UIFont(descriptor: rounded, size: size)
        }
        return system
    }

    static func swiftUIFont(size: CGFloat = pointSize) -> Font {
        Font(uiFont(size: size))
    }
}

/// Full-screen branded splash animation shown on launch and while the app warms up.
struct GOSplashAnimationView: View {
    /// Native SF Compact Rounded wordmark over the animation.
    var wordmarkStyle: SplashWordmarkStyle = .centeredNative
    var playsOnce = false
    /// Caps a single play-through; ignored while looping.
    var maxDuration: TimeInterval? = nil
    var onCompletion: ((Bool) -> Void)? = nil

    enum SplashWordmarkStyle {
        /// Animation only (no SwiftUI wordmark overlay).
        case lottieBaked
        /// Centered SwiftUI title in SF Compact Rounded Black.
        case centeredNative
    }

    private static let canvasSize = CGSize(width: 390, height: 844)

    var body: some View {
        GeometryReader { geo in
            if let duoName = Self.duoAnimationName(for: geo.size) {
                duoBody(name: duoName)
            } else if Self.usesWideCanvas(for: geo.size) {
                padBody
            } else {
                phoneBody
            }
        }
        .ignoresSafeArea()
    }

    /// Aspect-fill only suits windows close to the 390x844 canvas. Anything
    /// noticeably wider (iPad, both iPhone Duo displays) would crop away the
    /// train, so it uses the width-fitted layout instead.
    private static func usesWideCanvas(for size: CGSize) -> Bool {
        guard size.height > 0 else { return false }
        return size.width / size.height > (canvasSize.width / canvasSize.height) * 1.2
    }

    /// iPhone Duo has its own art for each display. No other iPhone window comes
    /// near these shapes: portrait phones are ~0.46 wide-to-tall, landscape ~2.2.
    private static func duoAnimationName(for size: CGSize) -> String? {
        guard UIDevice.current.userInterfaceIdiom == .phone, size.width > 0, size.height > 0 else { return nil }
        switch size.width / size.height {
        case 0.6..<0.8:
            // Closed and open-portrait are nearly the same shape; the inner display is far wider.
            return size.width < 560
                ? GOLottieView.duoClosedSplashAnimationName
                : GOLottieView.duoOpenPortraitSplashAnimationName
        case 1.2..<1.7: return GOLottieView.duoOpenSplashAnimationName
        default: return nil
        }
    }

    /// The Duo art fills the display, centered on the same axis as the wordmark. The
    /// wordmark is the shared native one, so it lands exactly where the launch screen drew it.
    private func duoBody(name: String) -> some View {
        ZStack {
            Color("SplashBackground")
                .ignoresSafeArea()
            GOLottieView(
                name: name,
                loopMode: playsOnce ? .playOnce : .loop,
                contentMode: .scaleAspectFill,
                maxDuration: playsOnce ? maxDuration : nil,
                onCompletion: onCompletion
            )
            // A new file when the Duo opens or closes mid-animation.
            .id(name)

            if wordmarkStyle == .centeredNative {
                centeredWordmark
                    .zIndex(1)
            }
        }
        .ignoresSafeArea()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(AppBranding.displayName) loading")
    }

    /// iPad: the animation is authored on a 390x844 phone canvas. Scale it to the full
    /// screen width (so the platform, train and track run edge to edge) and pin it to the
    /// bottom; the sky above is plain splash colour, so cropping the top is seamless. The
    /// wordmark matches the launch screen, as on every other device.
    private var padBody: some View {
        GeometryReader { geo in
            let canvas = Self.canvasSize
            let scale = geo.size.width / canvas.width
            let canvasHeight = canvas.height * scale

            Color("SplashBackground")
                .frame(width: geo.size.width, height: geo.size.height)
                // Overlays don't change the parent's size, so the taller-than-screen
                // animation canvas stays pinned to the bottom and overflows upward.
                .overlay(alignment: .bottom) {
                    GOLottieView(
                        name: GOLottieView.splashAnimationName,
                        loopMode: playsOnce ? .playOnce : .loop,
                        contentMode: .scaleAspectFit,
                        maxDuration: playsOnce ? maxDuration : nil,
                        onCompletion: onCompletion
                    )
                    .frame(width: geo.size.width, height: canvasHeight)
                }
                .overlay {
                    // Same wordmark, size and position as the launch screen, so the
                    // hand-off from it doesn't jump.
                    centeredWordmark
                }
                .clipped()
        }
        .ignoresSafeArea()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(AppBranding.displayName) loading")
    }

    private var phoneBody: some View {
        ZStack {
            Color("SplashBackground")
            GOLottieView(
                name: GOLottieView.splashAnimationName,
                loopMode: playsOnce ? .playOnce : .loop,
                contentMode: .scaleAspectFill,
                maxDuration: playsOnce ? maxDuration : nil,
                onCompletion: onCompletion
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: wordmarkStyle == .centeredNative ? .bottom : .center)

            if wordmarkStyle == .centeredNative {
                centeredWordmark
                    .zIndex(1)
            }
        }
        .ignoresSafeArea()
        .accessibilityElement(children: .combine)
        .accessibilityLabel("\(AppBranding.displayName) loading")
    }

    private var centeredWordmark: some View {
        GeometryReader { geo in
            VStack(spacing: 0) {
                Spacer()
                    .frame(height: max(geo.size.height * 0.155, 100))

                Text("GO Transit\nWatch")
                    .font(GOSplashWordmarkTypography.swiftUIFont())
                    .multilineTextAlignment(.center)
                    .foregroundStyle(GOSplashWordmarkTypography.color)
                    .frame(maxWidth: .infinity)

                Spacer(minLength: 0)
            }
        }
        .allowsHitTesting(false)
    }
}

/// Compact looping GO animation for inline loading states (lists, boards, sheets).
struct GOLoadingAnimation: View {
    var size: CGFloat = 120

    var body: some View {
        GOLottieView(name: GOLottieView.splashAnimationName, loopMode: .loop)
            .frame(width: size, height: size)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Loading")
    }
}
