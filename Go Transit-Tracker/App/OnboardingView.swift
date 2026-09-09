import CoreLocation
import SwiftUI
import UIKit
import UserNotifications

//
//  OnboardingView.swift
//  Five-page onboarding: welcome → location → notifications → commute route →
//  commute schedule. Permanent dark. TabView page style + fixed UIPageControl
//  chrome (dots stay in one place). Welcome: 3D GO cab car + Metal black→green
//  field. Canvas is pure black (#000000), not Flighty charcoal ink.
//

struct OnboardingView: View {
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.openURL) private var openURL
    @StateObject private var locationManager = LocationManager()
    @State private var page = 0
    @State private var isRequestingNotifications = false
    @State private var didRequestLocation = false
    @State private var isSavingCommute = false
    /// Shared across the two commute onboarding pages (route → schedule).
    @State private var commuteDraft = CommuteRoutineDraft.initial(from: AppSettings.shared)

    private let pageCount = 5

    private var isWelcomePage: Bool { page == 0 }

    private var isLocationDenied: Bool {
        let status = locationManager.authorizationStatus
        return status == .denied || status == .restricted
    }

    var body: some View {
        ZStack {
            // Single full-screen Metal field (not inside TabView — that sized green to the page).
            Group {
                if isWelcomePage {
                    OnboardingWelcomeMetalBackground()
                } else {
                    Color.black
                }
            }
            .ignoresSafeArea()

            VStack(spacing: 0) {
                // Real page view — swipe updates `page`, which drives the fixed dots.
                TabView(selection: $page) {
                    OnboardingWelcomePage()
                        .tag(0)

                    OnboardingLocationPage(
                        authorizationStatus: locationManager.authorizationStatus
                    )
                    .tag(1)

                    OnboardingNotificationsPage()
                        .tag(2)

                    OnboardingCommuteRoutePage(draft: $commuteDraft)
                        .tag(3)

                    OnboardingCommuteSchedulePage(draft: $commuteDraft)
                        .tag(4)
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .background(Color.clear)
                // Clear UIKit page chrome so the full-screen Metal field shows through.
                .background(OnboardingClearPageBackground())
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Fixed chrome: page control stays at one Y; button stack reserves 2-row height.
                VStack(spacing: 16) {
                    OnboardingUIPageControl(currentPage: $page, numberOfPages: pageCount)
                        .frame(height: 24)
                        .accessibilityLabel("Step \(page + 1) of \(pageCount)")

                    onboardingFooterActions
                        // Always reserve primary + secondary capsule height so dots never jump.
                        .frame(minHeight: 56 + 12 + 56, alignment: .top)
                }
                .padding(.horizontal, 24)
                .padding(.top, 8)
                .padding(.bottom, 22)
                .frame(maxWidth: .infinity)
                // Clear on welcome so Start / dots sit on the green field.
                .background(isWelcomePage ? Color.clear : Color.black)
            }
        }
        // Onboarding is always dark, independent of Settings appearance.
        .preferredColorScheme(.dark)
        .onChange(of: locationManager.authorizationStatus) { (_: CLAuthorizationStatus, status: CLAuthorizationStatus) in
            guard didRequestLocation else { return }
            switch status {
            case .authorizedWhenInUse, .authorizedAlways:
                settings.enableLocationBasedSuggestions()
                withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
                    page = 2
                }
            case .denied, .restricted:
                applyManualStationFallback()
            default:
                break
            }
        }
        .onAppear {
            settings.applyOnboardingFallbackRouteIfNeeded()
            commuteDraft = CommuteRoutineDraft.initial(from: settings)
        }
    }

    @ViewBuilder
    private var onboardingFooterActions: some View {
        switch page {
        case 0:
            OnboardingFooterActions(
                primaryTitle: "Start",
                primaryTrailingSystemImage: "arrow.right",
                primaryAction: { goToPage(1) }
            )
        case 1:
            if isLocationDenied {
                OnboardingFooterActions(
                    primaryTitle: "Continue without location",
                    primaryAction: {
                        applyManualStationFallback()
                        goToPage(2)
                    },
                    secondaryTitle: "Open Settings",
                    secondaryAction: openSystemSettings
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
                    secondaryTitle: "Continue without location",
                    secondaryAction: {
                        applyManualStationFallback()
                        goToPage(2)
                    }
                )
            }
        case 2:
            OnboardingFooterActions(
                primaryTitle: isRequestingNotifications ? "One sec…" : "Get notified",
                primaryAction: {
                    Task { await requestNotificationsAndContinue() }
                },
                primaryDisabled: isRequestingNotifications,
                secondaryTitle: "Skip for now",
                secondaryAction: { goToPage(3) }
            )
        case 3:
            OnboardingFooterActions(
                primaryTitle: "Continue",
                primaryAction: { goToPage(4) },
                secondaryTitle: "Skip for now",
                secondaryAction: finish
            )
        default:
            OnboardingFooterActions(
                primaryTitle: isSavingCommute ? "Saving…" : "Finish",
                primaryAction: {
                    Task { await saveCommuteAndFinish() }
                },
                primaryDisabled: isSavingCommute || commuteDraft.weekdays.isEmpty,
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

    private func requestNotificationsAndContinue() async {
        isRequestingNotifications = true
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        isRequestingNotifications = false
        goToPage(3)
    }

    private func saveCommuteAndFinish() async {
        isSavingCommute = true
        commuteDraft.normalizeWindow()
        await CommuteRoutineManager.shared.saveFromDraft(commuteDraft, enableIfPro: true)
        isSavingCommute = false
        finish()
    }

    private func finish() {
        settings.completeOnboarding()
    }

    private func applyManualStationFallback() {
        settings.disableLocationBasedSuggestions()
        settings.applyOnboardingFallbackRouteIfNeeded()
    }
}

// MARK: - Welcome Metal background

/// Full-bleed animated black → #2A9C64 plasma field (Metal). Sized to the root
/// ZStack (device), never to the TabView page.
private struct OnboardingWelcomeMetalBackground: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(
            .animation(
                minimumInterval: 1.0 / 60.0,
                paused: reduceMotion
            )
        ) { context in
            // Frozen when Reduce Motion is on — still shows the plasma look, no drift.
            let time = reduceMotion
                ? 0
                : context.date.timeIntervalSinceReferenceDate

            GeometryReader { proxy in
                Rectangle()
                    .fill(Color.black)
                    .colorEffect(
                        ShaderLibrary.onboardingWelcomeGradient(
                            .float2(Float(proxy.size.width), Float(proxy.size.height)),
                            .float(Float(time))
                        )
                    )
            }
        }
    }
}

/// Walks up from a SwiftUI-hosted UIView to clear UIKit page/scroll backgrounds
/// so the Metal field behind TabView is visible on the welcome step.
private struct OnboardingClearPageBackground: UIViewRepresentable {
    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        view.backgroundColor = .clear
        DispatchQueue.main.async {
            var ancestor: UIView? = view.superview
            while let current = ancestor {
                current.backgroundColor = .clear
                if current is UIScrollView || String(describing: type(of: current)).contains("Page") {
                    current.backgroundColor = .clear
                }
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

// MARK: - Page content (inside TabView)

/// Welcome hero: 3D GO cab (`AppGOtrain3dLarge`) bleeding off the left edge;
/// Welcome / name / tagline stacked tight above the page chrome.
/// Raster, not a template — livery (green / white / lime) has to stay.
/// Transparent page — Metal lives on the root ZStack only.
private struct OnboardingWelcomePage: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Spacer(minLength: 40)

            // Cab rides the left edge — cropped rear so it “comes off” screen.
            // Original rendering (not .template) so the 3D paint job isn’t flattened.
            GeometryReader { geo in
                let trainWidth = geo.size.width * 1.12
                Image("AppGOtrain3dLarge")
                    .resizable()
                    .scaledToFit()
                    .frame(width: trainWidth)
                    // Slight left push so the coupler / rear clips past the screen.
                    .offset(x: -(trainWidth * 0.08))
                    .frame(width: geo.size.width, height: geo.size.height, alignment: .leading)
                    .clipped()
            }
            // 2276×1280 asset ≈ 1.78:1 — ~220pt tall at phone width, hero not icon.
            .frame(height: 220)
            .accessibilityHidden(true)

            Spacer(minLength: 24)

            VStack(alignment: .leading, spacing: 8) {
                Text("Welcome to")
                    .font(.system(size: 20, weight: .regular, design: .rounded))
                    .foregroundStyle(Color.paper.opacity(0.85))

                Text(AppBranding.displayName)
                    .font(.system(size: 36, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.paper)
                    .multilineTextAlignment(.leading)
                    .minimumScaleFactor(0.75)
                    .lineLimit(2)

                Text("Fast GO train times, nearby stations, reminders, and service alerts.")
                    .font(.system(size: 15, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.paper.opacity(0.72))
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 4)
            }
            .padding(.leading, 24)
            .padding(.trailing, 32)
            .padding(.bottom, 8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Color.clear)
    }
}

private struct OnboardingLocationPage: View {
    let authorizationStatus: CLAuthorizationStatus

    private var isLocationDenied: Bool {
        authorizationStatus == .denied || authorizationStatus == .restricted
    }

    var body: some View {
        VStack(spacing: 20) {
            Spacer(minLength: 40)

            Text(isLocationDenied ? "Location off" : "Nearby stations")
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .foregroundStyle(Color.paper)
                .multilineTextAlignment(.center)
                .lineLimit(2)
                .minimumScaleFactor(0.72)
                .fixedSize(horizontal: false, vertical: true)

            VStack(spacing: 10) {
                if isLocationDenied {
                    Text("No problem — pick stations manually")
                    Text("Use the route picker on Trips or browse the Stops tab anytime")
                } else {
                    Text("Find GO stations near you")
                }
            }
            .font(.system(size: 17, weight: .semibold, design: .rounded))
            .foregroundStyle(Color.paper.opacity(0.78))
            .multilineTextAlignment(.center)
            .lineLimit(4)
            .minimumScaleFactor(0.78)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 12)

            Text(locationFooterCopy)
                .font(.system(size: 14, weight: .medium, design: .rounded))
                .foregroundStyle(Color.paper.opacity(0.55))
                .multilineTextAlignment(.center)
                .lineLimit(5)
                .minimumScaleFactor(0.78)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 18)

            Spacer(minLength: 16)

            // Radar lives in page content (not chrome) so page dots stay fixed.
            if !isLocationDenied {
                OnboardingRadar()
                    .frame(width: 120, height: 120)
                    .padding(.bottom, 8)
            }
        }
        .padding(.horizontal, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
    }

    private var locationFooterCopy: String {
        if isLocationDenied {
            return "Location stays off until you enable it in Settings. Schedules, maps, and alerts work without it."
        }
        return "Location is optional and only used for nearby stop suggestions. You can turn it off any time in Settings."
    }
}

private struct OnboardingNotificationsPage: View {
    private let benefits: [(icon: String, title: String, subtitle: String)] = [
        ("alarm.fill", "Before you leave", "Reminders so you make your train"),
        ("tram.fill", "While you're riding", "Live Activity updates on Lock Screen"),
        ("exclamationmark.bubble.fill", "When service changes", "Delays and alerts on your corridor"),
        ("calendar.badge.clock", "On commute days", "Window reminders for your usual ride"),
    ]

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                Spacer(minLength: 24)

                OnboardingNotificationHero()
                    .padding(.bottom, 28)

                Text("Get relevant notifications")
                    .font(.system(size: 28, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.paper)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 24)

                OnboardingBenefitList(items: benefits)
                    .padding(.bottom, 16)
            }
            .frame(maxWidth: .infinity)
        }
        .scrollIndicators(.hidden)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
    }
}

private struct OnboardingCommuteRoutePage: View {
    @Binding var draft: CommuteRoutineDraft

    var body: some View {
        VStack(spacing: 0) {
            Text("Your commute")
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .foregroundStyle(Color.paper)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 24)
                .padding(.top, 20)
                .padding(.bottom, 8)

            Text("Pick the stations you ride most days.")
                .font(.system(size: 15, weight: .medium, design: .rounded))
                .foregroundStyle(Color.paper.opacity(0.55))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 28)
                .padding(.bottom, 16)

            ScrollView {
                CommuteRoutineEditorFields(draft: $draft, section: .route)
                    .padding(.horizontal, 24)
            }
            .scrollIndicators(.hidden)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.black)
    }
}

private struct OnboardingCommuteSchedulePage: View {
    @EnvironmentObject private var entitlementManager: EntitlementManager
    @Binding var draft: CommuteRoutineDraft

    var body: some View {
        VStack(spacing: 0) {
            Text("When you ride")
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .foregroundStyle(Color.paper)
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 24)
                .padding(.top, 20)
                .padding(.bottom, 8)

            Text("We'll remind you about trains in this window.")
                .font(.system(size: 15, weight: .medium, design: .rounded))
                .foregroundStyle(Color.paper.opacity(0.55))
                .multilineTextAlignment(.center)
                .frame(maxWidth: .infinity)
                .padding(.horizontal, 28)
                .padding(.bottom, 16)

            ScrollView {
                VStack(spacing: 12) {
                    CommuteRoutineEditorFields(draft: $draft, section: .schedule)
                        .padding(.horizontal, 24)

                    if !entitlementManager.isProActive {
                        Text("Daily commute alerts are part of GO Rider Pro.")
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .foregroundStyle(Color.paper.opacity(0.55))
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 28)
                    }
                }
            }
            .scrollIndicators(.hidden)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .background(Color.black)
    }
}

// MARK: - Shared controls

/// UIKit page control bound to TabView selection — fixed chrome, tappable, swipe-synced.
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

private struct OnboardingBenefitList: View {
    let items: [(icon: String, title: String, subtitle: String)]

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            ForEach(items, id: \.title) { item in
                HStack(alignment: .top, spacing: 14) {
                    Image(systemName: item.icon)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(Color.paper)
                        .frame(width: 28, height: 28)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.title)
                            .font(.system(size: 16, weight: .bold, design: .rounded))
                            .foregroundStyle(Color.paper)
                        Text(item.subtitle)
                            .font(.system(size: 14, weight: .medium, design: .rounded))
                            .foregroundStyle(Color.paper.opacity(0.55))
                    }
                    Spacer(minLength: 0)
                }
            }
        }
        .padding(.horizontal, 28)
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
            Button(action: primaryAction) {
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
            }
            .buttonStyle(.plain)
            .disabled(primaryDisabled)
            .opacity(primaryDisabled ? 0.55 : 1)

            if let secondaryTitle, let secondaryAction {
                Button(action: secondaryAction) {
                    Text(secondaryTitle)
                        .font(.system(size: 18, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.paper)
                        .frame(maxWidth: .infinity)
                        .frame(height: 56)
                        .background(
                            Capsule()
                                .stroke(Color.paper.opacity(0.18), lineWidth: 1.5)
                        )
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// Klarna-style stacked notification banner illustration (lime brand accent).
private struct OnboardingNotificationHero: View {
    var body: some View {
        ZStack(alignment: .top) {
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color.lime.opacity(0.55))
                .frame(width: 200, height: 56)
                .offset(y: 28)

            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color.lime.opacity(0.85))
                .frame(width: 220, height: 56)
                .offset(y: 16)

            HStack(spacing: 14) {
                Circle()
                    .fill(Color.lime)
                    .frame(width: 44, height: 44)
                    .overlay {
                        Image(systemName: "bell.fill")
                            .font(.system(size: 18, weight: .bold))
                            .foregroundStyle(Color.contrastTextOnLime)
                    }

                VStack(alignment: .leading, spacing: 8) {
                    Capsule()
                        .fill(Color.paper.opacity(0.12))
                        .frame(width: 120, height: 8)
                    Capsule()
                        .fill(Color.paper.opacity(0.08))
                        .frame(width: 88, height: 8)
                }

                Spacer(minLength: 0)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 14)
            .frame(width: 240)
            .background(
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(Color(uiColor: .systemBackground))
            )
            .overlay {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .stroke(Color.paper.opacity(0.55), lineWidth: 2)
            }
            .shadow(color: Color.paper.opacity(0.08), radius: 12, y: 6)
        }
        .frame(height: 100)
        .accessibilityHidden(true)
    }
}

private struct OnboardingRadar: View {
    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.paper.opacity(0.22), lineWidth: 3)
            Circle()
                .stroke(Color.paper.opacity(0.18), lineWidth: 3)
                .scaleEffect(0.56)
            WedgeShape()
                .fill(Color.paper.opacity(0.12))
                .rotationEffect(.degrees(-20))
            Circle()
                .fill(Color.lime)
                .frame(width: 36, height: 36)
                .overlay(Circle().stroke(Color.paper, lineWidth: 8))
        }
    }
}

private struct WedgeShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let center = CGPoint(x: rect.midX, y: rect.midY)
        path.move(to: center)
        path.addArc(
            center: center,
            radius: min(rect.width, rect.height) * 0.5,
            startAngle: .degrees(-40),
            endAngle: .degrees(24),
            clockwise: false
        )
        path.closeSubpath()
        return path
    }
}
