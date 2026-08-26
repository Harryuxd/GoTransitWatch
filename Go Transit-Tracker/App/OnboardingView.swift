import CoreLocation
import SwiftUI
import UserNotifications

//
//  OnboardingView.swift
//  Ink pages, interwoven path mark, and a lime Get Started button.
//

struct OnboardingView: View {
    @EnvironmentObject private var settings: AppSettings
    @StateObject private var locationManager = LocationManager()
    @State private var page = 0
    @State private var isRequestingNotifications = false

    var body: some View {
        ZStack {
            Color.ink
                .ignoresSafeArea()

            TabView(selection: $page) {
                OnboardingWelcomeScreen {
                    withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
                        page = 1
                    }
                }
                .tag(0)

                OnboardingLocationScreen(
                    authorizationStatus: locationManager.authorizationStatus,
                    onContinue: {
                        locationManager.requestLocationIfNeeded()
                        enableLocationFeaturesIfAuthorized(locationManager.authorizationStatus)
                        withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
                            page = 2
                        }
                    },
                    onSkip: {
                        withAnimation(.spring(response: 0.38, dampingFraction: 0.86)) {
                            page = 2
                        }
                    }
                )
                .tag(1)

                OnboardingNotificationsScreen(
                    isRequesting: isRequestingNotifications,
                    onEnable: {
                        Task { await requestNotificationsAndFinish() }
                    },
                    onSkip: finish
                )
                .tag(2)
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
        }
        .preferredColorScheme(.dark)
        .onChange(of: locationManager.authorizationStatus) { _, status in
            enableLocationFeaturesIfAuthorized(status)
        }
    }

    private func requestNotificationsAndFinish() async {
        isRequestingNotifications = true
        _ = try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound, .badge])
        isRequestingNotifications = false
        finish()
    }

    private func finish() {
        settings.completeOnboarding()
    }

    private func enableLocationFeaturesIfAuthorized(_ status: CLAuthorizationStatus) {
        guard status == .authorizedWhenInUse || status == .authorizedAlways else { return }
        settings.enableLocationBasedSuggestions()
    }
}

private struct OnboardingWelcomeScreen: View {
    let onContinue: () -> Void

    var body: some View {
        OnboardingPageScaffold {
            Spacer(minLength: 46)

            VStack(spacing: 14) {
                GOTransitLogoImage(height: 36)

                Text("Welcome to\nGO Tracker")
                    .font(.system(size: 39, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
                    .lineLimit(2)
                    .minimumScaleFactor(0.72)
                    .fixedSize(horizontal: false, vertical: true)

                Text("Fast GO train times, nearby stations, reminders, and service alerts.")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .foregroundStyle(.white.opacity(0.86))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .minimumScaleFactor(0.78)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12)
            }

            Spacer()

            InterwovenPathMark(lineColor: Color.lime)
                .frame(width: 120, height: 44)

            ZStack(alignment: .bottom) {
                OnboardingCitySilhouette()
                    .foregroundStyle(.black.opacity(0.10))
                    .frame(height: 118)

                Image(systemName: "train.side.front.car")
                    .font(.system(size: 116, weight: .black))
                    .foregroundStyle(.white)
                    .shadow(color: .black.opacity(0.10), radius: 14, y: 8)
                    .padding(.bottom, 12)
            }

            OnboardingPrimaryButton(title: "Continue", action: onContinue)
                .padding(.bottom, 22)
        }
    }
}

private struct OnboardingLocationScreen: View {
    let authorizationStatus: CLAuthorizationStatus
    let onContinue: () -> Void
    let onSkip: () -> Void

    var body: some View {
        OnboardingPageScaffold {
            Spacer(minLength: 46)

            OnboardingIcon(systemName: "location.fill", size: 64)

            VStack(spacing: 20) {
                Text("Allow Location")
                    .font(.system(size: 38, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(2)
                    .minimumScaleFactor(0.72)
                    .fixedSize(horizontal: false, vertical: true)

                VStack(spacing: 10) {
                    Text("We’re a GO transit app")
                    Text("Location helps us find nearby GO stations")
                }
                .font(.system(size: 18, weight: .black, design: .rounded))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .minimumScaleFactor(0.78)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 8)

                OnboardingRadar()
                    .frame(width: 152, height: 152)
                    .padding(.top, 4)
            }

            Spacer()

            Text("Location is optional and only used for nearby stop suggestions. You can turn it off any time in System Settings.")
                .font(.system(size: 14, weight: .semibold, design: .rounded))
                .foregroundStyle(.white.opacity(0.90))
                .multilineTextAlignment(.center)
                .lineLimit(4)
                .minimumScaleFactor(0.78)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 18)

            OnboardingPrimaryButton(
                title: authorizationStatus == .denied ? "Continue" : "Continue",
                action: onContinue
            )

            Button("Maybe Later", action: onSkip)
                .font(.system(size: 17, weight: .black, design: .rounded))
                .foregroundStyle(.white)
                .padding(.bottom, 22)
        }
    }
}

private struct OnboardingNotificationsScreen: View {
    let isRequesting: Bool
    let onEnable: () -> Void
    let onSkip: () -> Void

    var body: some View {
        OnboardingPageScaffold {
            Spacer(minLength: 46)

            OnboardingIcon(systemName: "bell.badge.fill", size: 66)

            VStack(spacing: 20) {
                Text("Enable\nNotifications")
                    .font(.system(size: 38, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .lineSpacing(2)
                    .lineLimit(2)
                    .minimumScaleFactor(0.72)
                    .fixedSize(horizontal: false, vertical: true)

                OnboardingNotificationGlyph()
                    .frame(width: 210, height: 78)

                Text("Get reminders before departure, Live Activity updates, and important service alerts.")
                    .font(.system(size: 18, weight: .black, design: .rounded))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .lineLimit(4)
                    .minimumScaleFactor(0.78)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 12)
            }

            Spacer()

            OnboardingPrimaryButton(title: isRequesting ? "One sec..." : "Get Started", action: onEnable)
                .disabled(isRequesting)

            Button("Maybe Later", action: onSkip)
                .font(.system(size: 17, weight: .black, design: .rounded))
                .foregroundStyle(.white)
                .padding(.bottom, 22)
        }
    }
}

private struct OnboardingPageScaffold<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        VStack(spacing: 20) {
            content
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.horizontal, 24)
    }
}

private struct OnboardingIcon: View {
    let systemName: String
    let size: CGFloat

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.48, weight: .black))
            .foregroundStyle(.white)
            .frame(width: size, height: size)
            .overlay {
                Circle()
                    .stroke(.white, lineWidth: 7)
            }
    }
}

private struct OnboardingPrimaryButton: View {
    let title: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 21, weight: .black, design: .rounded))
                .foregroundStyle(Color.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.78)
                .frame(maxWidth: .infinity)
                .frame(height: 66)
                .background(Color.lime)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
        .padding(.top, 4)
    }
}

private struct OnboardingRadar: View {
    var body: some View {
        ZStack {
            Circle()
                .stroke(.white.opacity(0.22), lineWidth: 3)
            Circle()
                .stroke(.white.opacity(0.18), lineWidth: 3)
                .scaleEffect(0.56)
            WedgeShape()
                .fill(.white.opacity(0.12))
                .rotationEffect(.degrees(-20))
            Circle()
                .fill(.blue)
                .frame(width: 36, height: 36)
                .overlay(Circle().stroke(.white, lineWidth: 8))
        }
    }
}

private struct OnboardingNotificationGlyph: View {
    var body: some View {
        HStack(spacing: 18) {
            Capsule()
                .fill(.white)
                .frame(width: 82, height: 8)
                .overlay(alignment: .trailing) {
                    Circle()
                        .stroke(.white, lineWidth: 8)
                        .frame(width: 24, height: 24)
                }

            ZStack {
                Image(systemName: "alarm.fill")
                    .font(.system(size: 62, weight: .black))
                    .foregroundStyle(.yellow)
                Image(systemName: "checkmark")
                    .font(.system(size: 28, weight: .black))
                    .foregroundStyle(.white)
            }

            Capsule()
                .fill(.white)
                .frame(width: 82, height: 8)
                .overlay(alignment: .leading) {
                    Circle()
                        .stroke(.white, lineWidth: 8)
                        .frame(width: 24, height: 24)
                }
        }
    }
}

private struct OnboardingCitySilhouette: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: 0, y: rect.maxY))
        let buildings: [(CGFloat, CGFloat, CGFloat)] = [
            (0.00, 0.45, 0.10), (0.10, 0.70, 0.13), (0.22, 0.38, 0.10),
            (0.32, 0.82, 0.16), (0.50, 0.58, 0.12), (0.62, 0.75, 0.17),
            (0.82, 0.46, 0.13), (0.93, 0.62, 0.10),
        ]

        for building in buildings {
            let x = rect.width * building.0
            let width = rect.width * building.2
            let top = rect.maxY - rect.height * building.1
            path.addRect(CGRect(x: x, y: top, width: width, height: rect.maxY - top))
        }

        path.addRect(CGRect(x: 0, y: rect.maxY - 16, width: rect.width, height: 16))
        return path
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
