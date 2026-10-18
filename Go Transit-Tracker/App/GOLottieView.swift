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
    var onCompletion: ((Bool) -> Void)? = nil
    /// Optional font provider so baked text layers (e.g. the "Go Transit Watch"
    /// wordmark set in SF Compact Rounded-Black) render in the intended rounded
    /// black weight instead of Lottie's thin fallback.
    var fontProvider: AnimationFontProvider? = nil
    /// When set, replaces Lottie text-layer copy (e.g. hide baked wordmark for a SwiftUI overlay).
    var textProvider: AnimationKeypathTextProvider? = nil

    func makeUIView(context: Context) -> UIView {
        let container = UIView()
        container.backgroundColor = UIColor(named: "SplashBackground")
        container.clipsToBounds = true

        let animationView = LottieAnimationView(name: name)
        animationView.backgroundColor = .clear
        animationView.translatesAutoresizingMaskIntoConstraints = false
        animationView.contentMode = contentMode
        animationView.loopMode = loopMode
        animationView.animationSpeed = speed
        animationView.backgroundBehavior = .pauseAndRestore
        if let fontProvider {
            animationView.fontProvider = fontProvider
        }
        if let textProvider {
            animationView.textProvider = textProvider
        }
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
        animationView.contentMode = contentMode
        animationView.loopMode = loopMode
        animationView.animationSpeed = speed
        context.coordinator.onCompletion = onCompletion
        if !animationView.isAnimationPlaying, !context.coordinator.didFinish {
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

/// Renders Lottie text layers using the system **rounded, black-weight** font so the
/// GO wordmark matches its SF Compact Rounded-Black design (Lottie can't resolve that
/// family name on iOS and otherwise falls back to a thin, wider font that also clips).
/// Hides the baked Lottie wordmark so SwiftUI can draw a centered title instead.
final class BlankSplashWordmarkTextProvider: AnimationKeypathTextProvider {
    func text(for keypath: AnimationKeypath, sourceText: String) -> String? {
        let path = keypath.keys.joined(separator: ".")
        if sourceText.contains("Go Transit") || path.contains("Go Transit") {
            return ""
        }
        return nil
    }
}

final class RoundedBlackFontProvider: AnimationFontProvider {
    func fontFor(family: String, size: CGFloat) -> CTFont? {
        let font = GOSplashWordmarkTypography.uiFont(size: size)
        return CTFontCreateWithFontDescriptor(font.fontDescriptor, size, nil)
    }
}

/// Full-screen branded splash animation shown on launch and while the app warms up.
struct GOSplashAnimationView: View {
    /// Native SF Compact Rounded wordmark over the animation (Lottie text hidden).
    var wordmarkStyle: SplashWordmarkStyle = .centeredNative
    var playsOnce = false
    var onCompletion: ((Bool) -> Void)? = nil

    enum SplashWordmarkStyle {
        /// Lottie-drawn text (uses `RoundedBlackFontProvider`).
        case lottieBaked
        /// Centered SwiftUI title in SF Compact Rounded Black.
        case centeredNative
    }

    private static let canvasSize = CGSize(width: 390, height: 844)

    var body: some View {
        if UIDevice.current.userInterfaceIdiom == .pad {
            padBody
        } else {
            phoneBody
        }
    }

    /// iPad: the animation is authored on a 390x844 phone canvas. Scale it to the full
    /// screen width (so the platform, train and track run edge to edge) and pin it to the
    /// bottom; the sky above is plain splash colour, so cropping the top is seamless. The
    /// wordmark is drawn separately near the top at a tablet-appropriate size.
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
                        onCompletion: onCompletion,
                        textProvider: BlankSplashWordmarkTextProvider()
                    )
                    .frame(width: geo.size.width, height: canvasHeight)
                }
                .overlay(alignment: .top) {
                    Text("Go Transit\nWatch")
                        .font(GOSplashWordmarkTypography.swiftUIFont(size: geo.size.width > geo.size.height ? 84 : 96))
                        .multilineTextAlignment(.center)
                        .foregroundStyle(GOSplashWordmarkTypography.color)
                        .frame(maxWidth: .infinity)
                        .padding(.top, geo.size.height * (geo.size.width > geo.size.height ? 0.1 : 0.14))
                        .allowsHitTesting(false)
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
                onCompletion: onCompletion,
                fontProvider: wordmarkStyle == .lottieBaked ? RoundedBlackFontProvider() : nil,
                textProvider: wordmarkStyle == .centeredNative ? BlankSplashWordmarkTextProvider() : nil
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

                Text("Go Transit\nWatch")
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
