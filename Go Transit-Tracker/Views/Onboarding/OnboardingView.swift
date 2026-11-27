import SwiftUI
import UIKit
import UserNotifications

//
//  OnboardingView.swift
//  Go Transit-Tracker
//
//  New-user onboarding flow (light / white surface). Paged TabView with floating
//  chrome:
//
//    Welcome (GO splash animation) → Favourite lines & stations →
//    Notifications permission → finish
//
//  Location is not requested here: App Review (5.1.1(iv)) rejected a custom pre-prompt.
//  Routes asks with the system prompt alone when it first appears.
//
//  Favourites lead straight into notifications so riders connect the lines they pick
//  with the delay alerts they're opting into. The three feature pages render the flattened App Store screenshot slides
//  full-bleed (green art + baked-in headline); Welcome plays the looping GO splash
//  Lottie; the remaining pages sit on a white surface. The notifications page keeps
//  its cinematic dark glow. Chrome (Skip + page dots + CTAs) floats over the pages.
//

struct OnboardingView: View {
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    /// Set once the welcome splash finishes. The splash isn't a pager page, so riders
    /// can't swipe back to it.
    @State private var hasStarted = false
    @State private var page = Step.favourites.rawValue
    @State private var isRequestingNotifications = false
    /// Full window, including safe areas, for shape decisions.
    @State private var windowSize: CGSize = .zero
    /// Side safe-area insets (iPhone Duo's status column), applied to the pages by hand
    /// because the pager itself spans them.
    @State private var sideInsets = EdgeInsets()

    private enum Step: Int, CaseIterable {
        case welcome, favourites, notifications
    }

    private var isPad: Bool { usesWideShellLayout(horizontalSizeClass) }
    /// Short, wide phone windows (iPhone Duo's outer display) crop the tall
    /// full-bleed slides, so they use the scaled column layout iPad uses.
    private var isShortPhoneWindow: Bool {
        !isPad && windowSize.height > 0 && windowSize.width / windowSize.height > 0.6
    }
    private var usesColumnNotificationLayout: Bool { isPad || isShortPhoneWindow }
    /// Keeps buttons and copy at a comfortable reading width on iPad.
    private var chromeMaxWidth: CGFloat { isPad ? 560 : .infinity }

    /// Pager steps after the splash.
    private var steps: [Step] { [.favourites, .notifications] }
    private var pageCount: Int { steps.count }
    private var pageIndex: Int { steps.firstIndex(of: Step(rawValue: page) ?? .favourites) ?? 0 }
    private func nextPage() {
        let next = min(pageIndex + 1, steps.count - 1)
        goToPage(steps[next].rawValue)
    }
    private var isWelcomePage: Bool { !hasStarted }
    private var notificationsStep: Int { Step.notifications.rawValue }

    /// Lime splash / notification slides use the green underlay beneath the page host.
    private var usesSplashTabUnderlay: Bool {
        isWelcomePage || page == notificationsStep
    }

    var body: some View {
        ZStack(alignment: .top) {
            Color("SplashBackground")
                .ignoresSafeArea()
            if isWelcomePage {
                // The pager's UIKit child can inherit safe-area insets. Keep the
                // welcome art at the screen level so its canvas stays full-bleed.
                welcomePage
                    .allowsHitTesting(false)
            }
            if !isWelcomePage {
                // Full-bleed page colour, including under iPhone Duo's status
                // column, which the inset pager no longer covers.
                (page == notificationsStep ? Color("SplashBackground") : Color(uiColor: .systemBackground))
                    .ignoresSafeArea()
            }
            Color.clear
                .background(OnboardingForceLightAppearance())

            if hasStarted {
                // Native paging scroll view rather than `TabView(.page)`: the UIKit
                // pager clips its pages at iPhone Duo's status column and, when made to
                // span it, sizes its pages narrower than itself. Here each page is
                // exactly the display's width, so the station chip rows can scroll out
                // to the edge, and pages pad their content by `sideInsets` themselves.
                ScrollView(.horizontal) {
                    LazyHStack(spacing: 0) {
                        OnboardingFavouritesPage(sideInsets: sideInsets)
                            .padding(.top, 48 - OnboardingFavouritesPage.edgeFade)
                            // Ends just above the page dots and the Continue / Skip pair.
                            .padding(.bottom, 196)
                            .containerRelativeFrame([.horizontal, .vertical])
                            .id(Step.favourites.rawValue)

                        OnboardingNotificationPermissionPage(isPad: usesColumnNotificationLayout)
                            // The column layout paints its own full-height background under the footer.
                            .padding(.bottom, usesColumnNotificationLayout ? 0 : 188)
                            .padding(.leading, sideInsets.leading)
                            .padding(.trailing, sideInsets.trailing)
                            .containerRelativeFrame([.horizontal, .vertical])
                            .id(Step.notifications.rawValue)
                    }
                    .scrollTargetLayout()
                }
                .scrollTargetBehavior(.paging)
                .scrollPosition(id: pageScrollID)
                .scrollIndicators(.hidden)
                .scrollBounceBehavior(.basedOnSize)
                .background(OnboardingTabSplashUnderlay(isWelcomePage: usesSplashTabUnderlay))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .ignoresSafeArea()
                .transition(.opacity)
            }

            if !isWelcomePage {
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    onboardingFooter
                }
                .ignoresSafeArea(.keyboard)
            }
        }
        .ignoresSafeArea(edges: .bottom)
        .onGeometryChange(for: CGSize.self) { proxy in
            CGSize(
                width: proxy.size.width + proxy.safeAreaInsets.leading + proxy.safeAreaInsets.trailing,
                height: proxy.size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom
            )
        } action: { windowSize = $0 }
        .onGeometryChange(for: EdgeInsets.self) { proxy in
            EdgeInsets(top: 0, leading: proxy.safeAreaInsets.leading, bottom: 0, trailing: proxy.safeAreaInsets.trailing)
        } action: { sideInsets = $0 }
        .preferredColorScheme(.light)
        .onAppear {
            settings.applyOnboardingFallbackRouteIfNeeded()
        }
        .onChange(of: hasStarted) { _, started in
            // Analytics starts during the splash, so the first step logged is favourites.
            guard started else { return }
            AppAnalytics.logScreenView(.onboarding)
            AppAnalytics.logEvent(.onboardingStepViewed(step: "favourites"))
        }
        .onChange(of: page) { _, newPage in
            guard hasStarted else { return }
            AppAnalytics.logEvent(.onboardingStepViewed(step: newPage == notificationsStep ? "notifications" : "favourites"))
        }
    }

    // MARK: - Pages

    /// Welcome plays the GO splash once, for the same time as a returning launch, then
    /// moves straight on to favourites.
    private var welcomePage: some View {
        GOSplashAnimationView(
            wordmarkStyle: .centeredNative,
            playsOnce: true,
            maxDuration: RootLaunchGate.returningSplashDuration
        ) { finished in
            if finished { finishWelcome() }
        }
        .ignoresSafeArea()
        .task {
            try? await Task.sleep(for: .seconds(RootLaunchGate.returningSplashDuration + 0.2))
            finishWelcome()
        }
    }

    private func finishWelcome() {
        guard !hasStarted else { return }
        page = Step.favourites.rawValue
        withAnimation(.easeInOut(duration: 0.3)) { hasStarted = true }
    }

    // MARK: - Bottom chrome (dots + actions)

    private var onboardingFooter: some View {
        VStack(spacing: 16) {
            OnboardingUIPageControl(
                currentPage: Binding(
                    get: { pageIndex },
                    set: { page = steps[min(max($0, 0), steps.count - 1)].rawValue }
                ),
                numberOfPages: pageCount,
                onDark: false
            )
            .frame(height: 24)
            .accessibilityLabel("Step \(pageIndex + 1) of \(pageCount)")

            onboardingFooterActions
        }
        .padding(.horizontal, 24)
        .padding(.top, 28)
        .padding(.bottom, 32)
        .frame(maxWidth: chromeMaxWidth)
        .frame(maxWidth: .infinity)
        .background(footerScrim)
    }

    private var footerScrim: some View {
        Group {
            if page == notificationsStep && usesColumnNotificationLayout {
                // The column notifications page is a solid splash-colour canvas, so a scrim
                // only shows up as a pale band behind the buttons.
                Color.clear
            } else if page == notificationsStep {
                LinearGradient(
                    colors: [
                        Color("SplashBackground").opacity(0),
                        Color("SplashBackground").opacity(0.88),
                        Color("SplashBackground")
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            } else {
                LinearGradient(
                    colors: [
                        Color(uiColor: .systemBackground).opacity(0),
                        Color(uiColor: .systemBackground).opacity(0.92),
                        Color(uiColor: .systemBackground)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
        .ignoresSafeArea()
    }

    @ViewBuilder
    private var onboardingFooterActions: some View {
        switch Step(rawValue: page) ?? .favourites {
        case .welcome:
            EmptyView()
        case .favourites:
            // Picking favourites is optional, so Continue is always on.
            OnboardingFooterActions(
                primaryTitle: "Continue",
                primaryTrailingSystemImage: "arrow.right",
                primaryAction: { nextPage() },
                secondaryTitle: "Skip for now",
                secondaryShowsBorder: false,
                secondaryAction: { skipFavourites() }
            )
        case .notifications:
            OnboardingFooterActions(
                primaryTitle: isRequestingNotifications ? "One sec…" : "Get notified",
                primaryAction: {
                    Task { await requestNotificationsAndFinish() }
                },
                primaryDisabled: isRequestingNotifications,
                secondaryTitle: "Skip for now",
                secondaryShowsBorder: false,
                secondaryAction: { finish(method: "notification_skipped") }
            )
        }
    }

    // MARK: - Navigation / actions

    /// The paging scroll view's position, bound to `page`.
    private var pageScrollID: Binding<Int?> {
        Binding(get: { page }, set: { if let newPage = $0 { page = newPage } })
    }

    private func goToPage(_ index: Int) {
        withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
            page = index
        }
    }

    private func requestNotificationsAndFinish() async {
        isRequestingNotifications = true
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        FavouriteAlertPushManager.shared.refreshRegistration()
        isRequestingNotifications = false
        finish(method: "notification_prompt")
    }

    private func finish(method: String) {
        AppAnalytics.logEvent(.onboardingCompleted(method: method))
        settings.completeOnboarding()
        // New riders just saw the app fresh; What's New is for updates only.
        WhatsNewRelease.markSeen()
    }

    /// Skip for now on favourites drops any picks and moves on to notifications.
    private func skipFavourites() {
        settings.favoriteStationCodes = []
        settings.favoriteLineCodes = []
        AppAnalytics.logEvent(.onboardingFavouritesSkipped)
        nextPage()
    }
}

// MARK: - Liquid Glass primary CTA

private extension View {
    /// Tinted Liquid Glass capsule for the onboarding primary CTA (iOS 26+),
    /// with a solid-fill fallback on earlier systems.
    @ViewBuilder
    func onboardingPrimaryGlass(tint: Color) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            glassEffect(.regular.tint(tint).interactive(), in: Capsule())
        } else {
            background(tint, in: Capsule())
                .contentShape(Capsule())
        }
        #else
        background(tint, in: Capsule())
            .contentShape(Capsule())
        #endif
    }
}

/// Forces the real UIKit trait collection to **light** up the ancestor chain so the
/// onboarding's `Color.paper`-based text (near-black in Light Mode) renders correctly
/// on the white surface even when the device is in Dark Mode. SwiftUI's
/// `.preferredColorScheme(.light)` alone doesn't reliably cascade into `TabView(.page)`'s
/// UIPageViewController-backed child pages, which otherwise resolve dynamic colors
/// against the real system appearance. Stops short of the shared `UIWindow` so this
/// never leaks into the rest of the app once onboarding is dismissed.
private struct OnboardingForceLightAppearance: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        DispatchQueue.main.async { Self.applyOverride(.light, from: view) }
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        DispatchQueue.main.async { Self.applyOverride(.light, from: uiView) }
    }

    static func dismantleUIView(_ uiView: UIView, coordinator: ()) {
        applyOverride(.unspecified, from: uiView)
    }

    private static func applyOverride(_ style: UIUserInterfaceStyle, from view: UIView) {
        var ancestor: UIView? = view.superview
        while let current = ancestor, !(current is UIWindow) {
            current.overrideUserInterfaceStyle = style
            ancestor = current.superview
        }
    }
}

/// Clears the splash pages' UIKit paging host so the full-screen artwork beneath
/// it reaches the display edges; other pages keep the system background.
private struct OnboardingTabSplashUnderlay: UIViewRepresentable {
    var isWelcomePage: Bool

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        DispatchQueue.main.async { Self.applyPageBackground(from: view, isWelcomePage: isWelcomePage) }
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        DispatchQueue.main.async { Self.applyPageBackground(from: uiView, isWelcomePage: isWelcomePage) }
    }

    private static func applyPageBackground(from view: UIView, isWelcomePage: Bool) {
        // Let the full-screen welcome animation show through the page host.
        // Notifications still supply their own green artwork inside the pager.
        let fill = isWelcomePage ? UIColor.clear : UIColor.systemBackground
        var ancestor: UIView? = view.superview
        while let current = ancestor, !(current is UIWindow) {
            current.backgroundColor = fill
            ancestor = current.superview
        }
    }
}

// MARK: - Footer chrome

/// Fixed page dots that don't move between steps.
private struct OnboardingUIPageControl: UIViewRepresentable {
    @Binding var currentPage: Int
    var numberOfPages: Int
    var onDark: Bool

    func makeUIView(context: Context) -> UIPageControl {
        let control = UIPageControl()
        control.numberOfPages = numberOfPages
        control.currentPage = currentPage
        control.backgroundStyle = .minimal
        control.hidesForSinglePage = false
        control.addTarget(
            context.coordinator,
            action: #selector(Coordinator.valueChanged(_:)),
            for: .valueChanged
        )
        applyTint(control)
        return control
    }

    func updateUIView(_ uiView: UIPageControl, context: Context) {
        uiView.numberOfPages = numberOfPages
        if uiView.currentPage != currentPage {
            uiView.currentPage = currentPage
        }
        applyTint(uiView)
    }

    private func applyTint(_ control: UIPageControl) {
        let active: UIColor = onDark ? .white : UIColor(white: 0.12, alpha: 1)
        control.currentPageIndicatorTintColor = active
        control.pageIndicatorTintColor = active.withAlphaComponent(0.25)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(currentPage: $currentPage)
    }

    final class Coordinator: NSObject {
        var currentPage: Binding<Int>

        init(currentPage: Binding<Int>) {
            self.currentPage = currentPage
        }

        @objc func valueChanged(_ sender: UIPageControl) {
            currentPage.wrappedValue = sender.currentPage
        }
    }
}

/// Primary (Liquid Glass pill) + optional outlined secondary. Adapts to light or dark chrome.
private struct OnboardingFooterActions: View {
    var onDark: Bool = false
    let primaryTitle: String
    var primarySystemImage: String? = nil
    var primaryTrailingSystemImage: String? = nil
    let primaryAction: () -> Void
    var primaryDisabled: Bool = false
    var secondaryTitle: String? = nil
    var secondaryShowsBorder: Bool = true
    var secondaryAction: (() -> Void)? = nil

    /// Pill fill: dark charcoal on light pages, white on dark pages.
    private var primaryFill: Color { onDark ? Color.white : Color.paper }
    /// Label on the pill: inverse of the fill.
    private var primaryLabel: Color { onDark ? Color.paper : Color.white }
    private var secondaryLabel: Color { onDark ? Color.white : Color.paper }

    var body: some View {
        VStack(spacing: 12) {
            Button {
                ShellHaptics.lightImpact()
                primaryAction()
            } label: {
                HStack(spacing: 10) {
                    if let primarySystemImage {
                        Image(systemName: primarySystemImage)
                            .font(.system(size: 18, weight: .bold))
                    }
                    Text(LocalizedStringKey(primaryTitle))
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                    if let primaryTrailingSystemImage {
                        Image(systemName: primaryTrailingSystemImage)
                            .font(.system(size: 16, weight: .bold))
                    }
                }
                .foregroundStyle(primaryLabel)
                .frame(maxWidth: .infinity)
                .frame(height: 56)
                .onboardingPrimaryGlass(tint: primaryFill)
            }
            .buttonStyle(.plain)
            .disabled(primaryDisabled)
            .opacity(primaryDisabled ? 0.55 : 1)

            if let secondaryTitle, let secondaryAction {
                Button {
                    ShellHaptics.lightImpact()
                    secondaryAction()
                } label: {
                    Text(LocalizedStringKey(secondaryTitle))
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .foregroundStyle(secondaryLabel)
                        .frame(maxWidth: .infinity)
                        .frame(height: 56)
                        .background {
                            if secondaryShowsBorder {
                                Capsule()
                                    .stroke(secondaryLabel.opacity(0.2), lineWidth: 1.5)
                            }
                        }
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }
}
