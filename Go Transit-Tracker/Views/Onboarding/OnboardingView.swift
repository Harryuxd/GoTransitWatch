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
//    Welcome (GO splash animation) → Favourite lines & stations →
//    Notifications permission → Location permission → finish
//
//  Favourites lead straight into notifications so riders connect the lines they pick
//  with the delay alerts they're opting into. The three feature pages render the flattened App Store screenshot slides
//  full-bleed (green art + baked-in headline); Welcome plays the looping GO splash
//  Lottie; the remaining pages sit on a white surface. The notifications page keeps
//  its cinematic dark glow. Chrome (Skip + page dots + CTAs) floats over the pages.
//

struct OnboardingView: View {
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.openURL) private var openURL
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @StateObject private var locationManager = LocationManager()
    @State private var page = 0
    @State private var isRequestingNotifications = false
    @State private var didRequestLocation = false
    @State private var completionMethod = "notification_skipped"

    private enum Step: Int, CaseIterable {
        case welcome, favourites, notifications, location
    }

    private var isPad: Bool { isPadRegularLayout(horizontalSizeClass) }
    /// Keeps buttons and copy at a comfortable reading width on iPad.
    private var chromeMaxWidth: CGFloat { isPad ? 560 : .infinity }

    private var steps: [Step] { Step.allCases }
    private var pageCount: Int { steps.count }
    private var pageIndex: Int { steps.firstIndex(of: Step(rawValue: page) ?? .welcome) ?? 0 }
    private func nextPage() {
        let next = min(pageIndex + 1, steps.count - 1)
        goToPage(steps[next].rawValue)
    }
    private var isWelcomePage: Bool { page == Step.welcome.rawValue }
    private var locationStep: Int { Step.location.rawValue }
    private var notificationsStep: Int { Step.notifications.rawValue }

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

                OnboardingFavouritesPage()
                    .padding(.top, 48)
                    .padding(.bottom, 164)
                    .tag(Step.favourites.rawValue)

                OnboardingNotificationPermissionPage(isPad: isPad)
                    // iPad paints its own full-height background under the footer.
                    .padding(.bottom, isPad ? 0 : 188)
                    .tag(Step.notifications.rawValue)

                OnboardingLocationPage(authorizationStatus: locationManager.authorizationStatus)
                    .tag(Step.location.rawValue)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .background(OnboardingTabSplashUnderlay(isWelcomePage: usesSplashTabUnderlay))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .ignoresSafeArea()

            if showsOnboardingSkipBar {
                onboardingSkipBar
                    .padding(.horizontal, 24)
                    .frame(maxWidth: isPad ? 760 : .infinity)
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
                finish(method: completionMethod)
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
        return Color.paper.opacity(0.6)
    }

    // MARK: - Bottom chrome (dots + actions)

    private var onboardingFooter: some View {
        VStack(spacing: 16) {
            OnboardingUIPageControl(
                currentPage: Binding(
                    get: { pageIndex },
                    set: { permissionAwarePage.wrappedValue = steps[min(max($0, 0), steps.count - 1)].rawValue }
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
            if page == notificationsStep && isPad {
                // The iPad notifications page is a solid splash-colour canvas, so a scrim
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
        switch Step(rawValue: page) ?? .welcome {
        case .welcome:
            EmptyView()
        case .favourites:
            OnboardingFooterActions(
                primaryTitle: "Continue",
                primaryTrailingSystemImage: "arrow.right",
                primaryAction: { nextPage() },
                primaryDisabled: !hasFavouritesSelection
            )
        case .location:
            if isLocationDenied {
                OnboardingFooterActions(
                        primaryTitle: "Continue without location",
                    primaryAction: {
                        applyManualStationFallback()
                        finish(method: completionMethod)
                    },
                    secondaryTitle: "Open Settings",
                    secondaryAction: openSystemSettings
                )
            } else if isLocationAuthorized {
                OnboardingFooterActions(
                        primaryTitle: "Start tracking",
                    primaryTrailingSystemImage: "arrow.right",
                    primaryAction: {
                        settings.enableLocationBasedSuggestions()
                        finish(method: completionMethod)
                    }
                )
            } else {
                OnboardingFooterActions(
                        primaryTitle: locationPrimaryTitle,
                    primaryAction: requestLocationPermission,
                    primaryDisabled: didRequestLocation
                        && locationManager.authorizationStatus == .notDetermined
                )
            }
        case .notifications:
            OnboardingFooterActions(
                primaryTitle: isRequestingNotifications ? "One sec…" : "Get notified",
                primaryAction: {
                    Task { await requestNotificationsAndContinue() }
                },
                primaryDisabled: isRequestingNotifications,
                secondaryTitle: "Skip for now",
                secondaryShowsBorder: false,
                secondaryAction: {
                    completionMethod = "notification_skipped"
                    nextPage()
                }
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
                goToPage(Step.favourites.rawValue)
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
            .frame(maxWidth: chromeMaxWidth)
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

    private func requestNotificationsAndContinue() async {
        isRequestingNotifications = true
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        FavouriteAlertPushManager.shared.refreshRegistration()
        isRequestingNotifications = false
        completionMethod = "notification_prompt"
        nextPage()
    }

    private func finish(method: String) {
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
