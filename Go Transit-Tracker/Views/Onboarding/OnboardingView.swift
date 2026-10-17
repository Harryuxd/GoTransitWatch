import CoreLocation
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
//    Welcome (GO splash animation) → Live tracking → Routes & map →
//    Widgets & Live Activities → Favourite lines & stations → Location permission →
//    Notifications permission → finish
//
//  The three feature pages render the flattened App Store screenshot slides
//  full-bleed (green art + baked-in headline); Welcome plays the looping GO splash
//  Lottie; the remaining pages sit on a white surface. The notifications page keeps
//  its cinematic dark glow. Chrome (Skip + page dots + CTAs) floats over the pages.
//

struct OnboardingView: View {
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.openURL) private var openURL
    @StateObject private var locationManager = LocationManager()
    @State private var page = 0
    @State private var isRequestingNotifications = false
    @State private var didRequestLocation = false

    private enum Step: Int, CaseIterable {
        case welcome, liveTracking, routes, widgets, favourites, location, notifications
    }

    private var pageCount: Int { Step.allCases.count }
    private var isWelcomePage: Bool { page == Step.welcome.rawValue }
    private var locationStep: Int { Step.location.rawValue }
    private var notificationsStep: Int { Step.notifications.rawValue }

    /// Pages painted on a dark surface — the full-bleed App Store slides use their own
    /// green art and the notifications page keeps its cinematic dark glow. Chrome
    /// (Skip, dots, CTAs) switches to light-on-dark styling over these.
    private var isDarkChromePage: Bool {
        switch Step(rawValue: page) ?? .welcome {
        case .liveTracking, .routes, .widgets:
            return true
        default:
            return false
        }
    }

    /// Lime splash / notification slides use the green underlay beneath the page host.
    private var usesSplashTabUnderlay: Bool {
        isWelcomePage || page == notificationsStep
    }

    private var isLocationDenied: Bool {
        let status = locationManager.authorizationStatus
        return status == .denied || status == .restricted
    }

    private var isLocationAuthorized: Bool {
        switch locationManager.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            return true
        default:
            return false
        }
    }

    /// Skip is only shown on the white favourites step — on green slides, welcome, location,
    /// and notifications it was hard to read or redundant with footer actions.
    private var showsOnboardingSkipBar: Bool {
        page == Step.favourites.rawValue
    }

    private var permissionAwarePage: Binding<Int> {
        Binding(get: { page }, set: { next in
            if page == locationStep, next != page,
               locationManager.authorizationStatus == .notDetermined {
                requestLocationPermission()
                return
            }
            page = next
        })
    }

    private func requestLocationPermission() {
        guard !didRequestLocation else { return }
        didRequestLocation = true
        locationManager.requestLocationIfNeeded()
    }

    private var hasFavouritesSelection: Bool {
        !settings.favoriteLineCodes.isEmpty || !settings.favoriteStationCodes.isEmpty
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
                Color(uiColor: .systemBackground)
                    .ignoresSafeArea()
            }
            Color.clear
                .background(OnboardingForceLightAppearance())

            TabView(selection: permissionAwarePage) {
                Color.clear
                    .tag(Step.welcome.rawValue)

                featureSlide("OnboardingSlideLive")
                    .tag(Step.liveTracking.rawValue)

                featureSlide("OnboardingSlideTrip")
                    .tag(Step.routes.rawValue)

                featureSlide("OnboardingSlideWidgets")
                    .tag(Step.widgets.rawValue)

                OnboardingFavouritesPage()
                    .padding(.top, 48)
                    .padding(.bottom, 164)
                    .tag(Step.favourites.rawValue)

                OnboardingLocationPage(authorizationStatus: locationManager.authorizationStatus)
                    .tag(Step.location.rawValue)

                OnboardingNotificationPermissionPage()
                    .padding(.bottom, 188)
                    .tag(Step.notifications.rawValue)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .background(OnboardingTabSplashUnderlay(isWelcomePage: usesSplashTabUnderlay))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea()

            if showsOnboardingSkipBar {
                onboardingSkipBar
                    .padding(.horizontal, 24)
            }

            if !isWelcomePage {
                VStack(spacing: 0) {
                    Spacer(minLength: 0)
                    onboardingFooter
                }
                .ignoresSafeArea(.keyboard)
            }

            if isWelcomePage {
                onboardingWelcomeFloatingCTA
            }
        }
        .ignoresSafeArea(edges: [.horizontal, .bottom])
        .preferredColorScheme(.light)
        .onChange(of: locationManager.authorizationStatus) { (_: CLAuthorizationStatus, status: CLAuthorizationStatus) in
            guard didRequestLocation, page == locationStep else { return }
            switch status {
            case .authorizedWhenInUse, .authorizedAlways:
                settings.enableLocationBasedSuggestions()
                goToPage(notificationsStep)
            case .denied, .restricted:
                applyManualStationFallback()
            default:
                break
            }
        }
        .onAppear {
            settings.applyOnboardingFallbackRouteIfNeeded()
        }
    }

    // MARK: - Pages

    /// Welcome plays the looping GO splash animation; the Get started CTA floats over it.
    private var welcomePage: some View {
        GOSplashAnimationView(wordmarkStyle: .centeredNative)
            .ignoresSafeArea()
    }

    /// A flattened App Store screenshot slide rendered edge-to-edge.
    private func featureSlide(_ imageName: String) -> some View {
        Image(imageName)
            .resizable()
            .scaledToFill()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            .ignoresSafeArea()
            .accessibilityHidden(true)
    }

    // MARK: - Top chrome (Skip)

    private var onboardingSkipBar: some View {
        HStack {
            Spacer(minLength: 0)

            Button {
                ShellHaptics.lightImpact()
                skipOnboarding()
            } label: {
                Text("Skip")
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .foregroundStyle(skipForeground)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Skip onboarding")
        }
    }

    private var skipForeground: Color {
        if isWelcomePage || page == notificationsStep { return Color.black.opacity(0.5) }
        return isDarkChromePage ? Color.white.opacity(0.9) : Color.paper.opacity(0.6)
    }

    // MARK: - Bottom chrome (dots + actions)

    private var onboardingFooter: some View {
        VStack(spacing: 16) {
            OnboardingUIPageControl(
                currentPage: permissionAwarePage,
                numberOfPages: pageCount,
                onDark: isDarkChromePage
            )
            .frame(height: 24)
            .accessibilityLabel("Step \(page + 1) of \(pageCount)")

            onboardingFooterActions
        }
        .padding(.horizontal, 24)
        .padding(.top, 28)
        .padding(.bottom, 32)
        .frame(maxWidth: .infinity)
        .background(footerScrim)
    }

    private var footerScrim: some View {
        Group {
            if isDarkChromePage {
                LinearGradient(
                    colors: [
                        Color.black.opacity(0),
                        Color.black.opacity(0.45),
                        Color.black.opacity(0.72)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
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
        switch Step(rawValue: page) ?? .welcome {
        case .welcome:
            EmptyView()
        case .liveTracking, .routes, .widgets:
            OnboardingFooterActions(
                onDark: isDarkChromePage,
                primaryTitle: "Continue",
                primaryTrailingSystemImage: "arrow.right",
                primaryAction: { goToPage(page + 1) }
            )
        case .favourites:
            OnboardingFooterActions(
                onDark: isDarkChromePage,
                primaryTitle: "Continue",
                primaryTrailingSystemImage: "arrow.right",
                primaryAction: { goToPage(page + 1) },
                primaryDisabled: !hasFavouritesSelection
            )
        case .location:
            if isLocationDenied {
                OnboardingFooterActions(
                    onDark: isDarkChromePage,
                    primaryTitle: "Continue without location",
                    primaryAction: {
                        applyManualStationFallback()
                        goToPage(notificationsStep)
                    },
                    secondaryTitle: "Open Settings",
                    secondaryAction: openSystemSettings
                )
            } else if isLocationAuthorized {
                OnboardingFooterActions(
                    onDark: isDarkChromePage,
                    primaryTitle: "Continue",
                    primaryTrailingSystemImage: "arrow.right",
                    primaryAction: {
                        settings.enableLocationBasedSuggestions()
                        goToPage(notificationsStep)
                    }
                )
            } else {
                OnboardingFooterActions(
                    onDark: isDarkChromePage,
                    primaryTitle: locationPrimaryTitle,
                    primaryAction: requestLocationPermission,
                    primaryDisabled: didRequestLocation
                        && locationManager.authorizationStatus == .notDetermined
                )
            }
        case .notifications:
            OnboardingFooterActions(
                onDark: isDarkChromePage,
                primaryTitle: isRequestingNotifications ? "One sec…" : "Get notified",
                primaryAction: {
                    Task { await requestNotificationsAndFinish() }
                },
                primaryDisabled: isRequestingNotifications,
                secondaryTitle: "Skip for now",
                secondaryShowsBorder: false,
                secondaryAction: { finish() }
            )
        }
    }

    private var locationPrimaryTitle: String {
        if didRequestLocation, locationManager.authorizationStatus == .notDetermined {
            return "Waiting for permission…"
        }
        return "Continue"
    }

    // MARK: - Welcome CTA (floating, Liquid Glass on iOS 26+)

    private var onboardingWelcomeFloatingCTA: some View {
        VStack {
            Spacer()
            Button {
                ShellHaptics.lightImpact()
                goToPage(Step.liveTracking.rawValue)
            } label: {
                HStack(spacing: 10) {
                    Text("Get started")
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                    Image(systemName: "arrow.right")
                        .font(.system(size: 16, weight: .bold))
                }
                .foregroundStyle(Color(uiColor: .systemBackground))
                .frame(maxWidth: .infinity)
                .frame(height: 56)
                .onboardingPrimaryGlass(tint: Color.paper)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 24)
            .padding(.bottom, 156)
            .accessibilityLabel("Get started")
        }
        .allowsHitTesting(true)
    }

    // MARK: - Navigation / actions

    private func goToPage(_ index: Int) {
        withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
            page = index
        }
    }

    private func openSystemSettings() {
        if let url = URL(string: UIApplication.openSettingsURLString) {
            openURL(url)
        }
    }

    private func requestNotificationsAndFinish() async {
        isRequestingNotifications = true
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        FavouriteAlertPushManager.shared.refreshRegistration()
        isRequestingNotifications = false
        finish(method: "notification_prompt")
    }

    private func finish(method: String = "notification_skipped") {
        AppAnalytics.logEvent(.onboardingCompleted(method: method))
        settings.completeOnboarding()
    }

    /// Skip exits onboarding immediately (same end state as finishing without optional steps).
    private func skipOnboarding() {
        applyManualStationFallback()
        finish(method: "skipped")
    }

    private func applyManualStationFallback() {
        settings.disableLocationBasedSuggestions()
        settings.applyOnboardingFallbackRouteIfNeeded()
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
                    Text(primaryTitle)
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
                    Text(secondaryTitle)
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
