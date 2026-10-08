import CoreLocation
import SwiftUI
import UIKit
import UserNotifications

//
//  OnboardingView.swift
//  Go Transit-Tracker
//
//  New-user onboarding flow (always dark). Paged TabView with fixed footer chrome:
//
//    Welcome → Live tracking → Routes & map → Widgets & Live Activities →
//    Favourite lines & stations → Location permission → Notifications permission → finish
//
//  Welcome reuses launch splash art + floating Get started; other pages on black.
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

    var body: some View {
        ZStack {
            Group {
                if isWelcomePage {
                    SplashBrandingLayout()
                } else {
                    Color.black
                }
            }
            .ignoresSafeArea()
            .background(OnboardingForceDarkAppearance())

            VStack(spacing: 0) {
                onboardingSkipBar

                TabView(selection: $page) {
                    Color.clear
                        .tag(Step.welcome.rawValue)

                    OnboardingFeatureShowcasePage(showcase: OnboardingShowcases.liveTracking)
                        .tag(Step.liveTracking.rawValue)

                    OnboardingFeatureShowcasePage(showcase: OnboardingShowcases.routesMap)
                        .tag(Step.routes.rawValue)

                    OnboardingFeatureShowcasePage(showcase: OnboardingShowcases.widgets)
                        .tag(Step.widgets.rawValue)

                    OnboardingFavouritesPage()
                        .tag(Step.favourites.rawValue)

                    OnboardingLocationPage(authorizationStatus: locationManager.authorizationStatus)
                        .tag(Step.location.rawValue)

                    OnboardingNotificationPermissionPage()
                        .tag(Step.notifications.rawValue)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .background(Color.clear)
                .background(OnboardingClearPageBackground())
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if !isWelcomePage {
                    VStack(spacing: 14) {
                        OnboardingUIPageControl(currentPage: $page, numberOfPages: pageCount)
                            .frame(height: 24)
                            .accessibilityLabel("Step \(page + 1) of \(pageCount)")

                        onboardingFooterActions
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 8)
                    .padding(.bottom, 4)
                    .frame(maxWidth: .infinity)
                    .background(Color.black)
                    .safeAreaPadding(.bottom, 22)
                }
            }

            if isWelcomePage {
                onboardingWelcomeFloatingCTA
            }
        }
        .preferredColorScheme(.dark)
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
        .sheet(isPresented: $showPromoCodeSheet) {
            PromoCodeRedemptionSheet()
        }
    }

    @State private var showPromoCodeSheet = false

    private var onboardingSkipBar: some View {
        HStack {
            Button {
                ShellHaptics.selection()
                showPromoCodeSheet = true
            } label: {
                HStack(spacing: 4) {
                    Image(systemName: "ticket.fill")
                        .font(.system(size: 13))
                    Text("Promo Code")
                        .font(.system(size: 15, weight: .semibold, design: .rounded))
                }
                .foregroundStyle(isWelcomePage ? Color.black.opacity(0.65) : Color.lime)
                .padding(.horizontal, 4)
                .padding(.vertical, 8)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Redeem promo code")

            Spacer(minLength: 0)

            Button {
                ShellHaptics.lightImpact()
                skipOnboarding()
            } label: {
                Text("Skip")
                    .font(.system(size: 17, weight: .semibold, design: .rounded))
                    .foregroundStyle(isWelcomePage ? Color.black.opacity(0.45) : Color.lime)
                    .padding(.horizontal, 4)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Skip onboarding")
        }
        .padding(.horizontal, 24)
        .padding(.top, 2)
        .padding(.bottom, 4)
    }

    @ViewBuilder
    private var onboardingFooterActions: some View {
        switch Step(rawValue: page) ?? .welcome {
        case .welcome:
            OnboardingFooterActions(
                primaryTitle: "Get started",
                primaryTrailingSystemImage: "arrow.right",
                primaryAction: { goToPage(page + 1) }
            )
        case .liveTracking, .routes, .widgets:
            OnboardingFooterActions(
                primaryTitle: "Continue",
                primaryTrailingSystemImage: "arrow.right",
                primaryAction: { goToPage(page + 1) }
            )
        case .favourites:
            OnboardingFooterActions(
                primaryTitle: "Continue",
                primaryTrailingSystemImage: "arrow.right",
                primaryAction: { goToPage(page + 1) }
            )
        case .location:
            if isLocationDenied {
                OnboardingFooterActions(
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
                    primaryTitle: "Continue",
                    primaryTrailingSystemImage: "arrow.right",
                    primaryAction: {
                        settings.enableLocationBasedSuggestions()
                        goToPage(notificationsStep)
                    },
                    secondaryTitle: "Not now",
                    secondaryAction: {
                        applyManualStationFallback()
                        goToPage(notificationsStep)
                    }
                )
            } else {
                OnboardingFooterActions(
                    primaryTitle: locationPrimaryTitle,
                    primarySystemImage: "location.fill",
                    primaryAction: {
                        didRequestLocation = true
                        locationManager.requestLocationIfNeeded()
                    },
                    primaryDisabled: didRequestLocation
                        && locationManager.authorizationStatus == .notDetermined,
                    secondaryTitle: "Not now",
                    secondaryAction: {
                        applyManualStationFallback()
                        goToPage(notificationsStep)
                    }
                )
            }
        case .notifications:
            OnboardingFooterActions(
                primaryTitle: isRequestingNotifications ? "One sec…" : "Get notified",
                primaryAction: {
                    Task { await requestNotificationsAndFinish() }
                },
                primaryDisabled: isRequestingNotifications,
                secondaryTitle: "Skip for now",
                secondaryAction: finish
            )
        }
    }

    private var locationPrimaryTitle: String {
        if didRequestLocation, locationManager.authorizationStatus == .notDetermined {
            return "Waiting for permission…"
        }
        return "Enable location"
    }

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
        finish()
    }

    private func finish() {
        settings.completeOnboarding()
    }

    /// Skip exits onboarding immediately (same end state as finishing without optional steps).
    private func skipOnboarding() {
        applyManualStationFallback()
        finish()
    }

    private func applyManualStationFallback() {
        settings.disableLocationBasedSuggestions()
        settings.applyOnboardingFallbackRouteIfNeeded()
    }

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
                .background(Color.paper, in: Capsule())
                .shadow(color: Color.black.opacity(0.18), radius: 16, y: 8)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 24)
            .padding(.bottom, 28)
            .accessibilityLabel("Get started")
        }
        .safeAreaPadding(.bottom, 28)
        .allowsHitTesting(true)
    }
}

/// Walks up from a SwiftUI-hosted UIView to clear UIKit page/scroll backgrounds so
/// the Metal field behind TabView is visible on the welcome step.
/// SwiftUI's `.preferredColorScheme(.dark)` on `OnboardingView` doesn't reliably cascade
/// into `TabView(.page)` content: each page is hosted in its own child view controller
/// (backed by `UIPageViewController`), and in Light Mode those pages can resolve dynamic /
/// named colors (e.g. `Color.paper`, which is near-black in Light Mode by design for the
/// rest of the app) against the *actual* system appearance instead of the SwiftUI-level
/// override — rendering near-invisible dark-on-black text. Force the real UIKit trait
/// collection dark up the ancestor chain (stopping short of the shared `UIWindow`, so this
/// never leaks into the rest of the app once onboarding is dismissed) to make onboarding
/// reliably dark regardless of the device's system appearance.
private struct OnboardingForceDarkAppearance: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        DispatchQueue.main.async { Self.applyOverride(.dark, from: view) }
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        DispatchQueue.main.async { Self.applyOverride(.dark, from: uiView) }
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

private struct OnboardingClearPageBackground: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        DispatchQueue.main.async {
            var ancestor: UIView? = view.superview
            while let current = ancestor {
                current.backgroundColor = .clear
                ancestor = current.superview
            }
        }
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        DispatchQueue.main.async {
            var ancestor: UIView? = uiView.superview
            while let current = ancestor {
                current.backgroundColor = .clear
                ancestor = current.superview
            }
        }
    }
}

// MARK: - Footer chrome

/// Fixed page dots that don't move between steps.
private struct OnboardingUIPageControl: UIViewRepresentable {
    @Binding var currentPage: Int
    var numberOfPages: Int

    func makeUIView(context: Context) -> UIPageControl {
        let control = UIPageControl()
        control.numberOfPages = numberOfPages
        control.currentPage = currentPage
        control.currentPageIndicatorTintColor = UIColor.white
        control.pageIndicatorTintColor = UIColor.white.withAlphaComponent(0.25)
        control.backgroundStyle = .minimal
        control.hidesForSinglePage = false
        control.addTarget(
            context.coordinator,
            action: #selector(Coordinator.valueChanged(_:)),
            for: .valueChanged
        )
        return control
    }

    func updateUIView(_ uiView: UIPageControl, context: Context) {
        uiView.numberOfPages = numberOfPages
        if uiView.currentPage != currentPage {
            uiView.currentPage = currentPage
        }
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

/// Solid primary + optional outlined secondary — dark onboarding (white pill / outline).
private struct OnboardingFooterActions: View {
    let primaryTitle: String
    var primarySystemImage: String? = nil
    var primaryTrailingSystemImage: String? = nil
    let primaryAction: () -> Void
    var primaryDisabled: Bool = false
    var secondaryTitle: String? = nil
    var secondaryAction: (() -> Void)? = nil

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
                .foregroundStyle(Color(uiColor: .systemBackground))
                .frame(maxWidth: .infinity)
                .frame(height: 56)
                .background(Color.paper, in: Capsule())
                .contentShape(Capsule())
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
                        .foregroundStyle(Color.paper)
                        .frame(maxWidth: .infinity)
                        .frame(height: 56)
                        .background(
                            Capsule()
                                .stroke(Color.paper.opacity(0.18), lineWidth: 1.5)
                        )
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }
}
