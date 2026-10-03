import SwiftUI

//
//  OnboardingFeatureShowcasePage.swift
//  Go Transit-Tracker
//
//  A single feature-highlight onboarding page: headline + supporting copy above a
//  reserved visual area (screenshots TBD). The three highlight pages (live
//  tracking, routes & map, widgets & Live Activities) share this layout.
//

struct OnboardingFeatureShowcase {
    let title: String
    let subtitle: String
}

struct OnboardingFeatureShowcasePage: View {
    let showcase: OnboardingFeatureShowcase
    private let phoneWidth: CGFloat = 224

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)

            VStack(spacing: 10) {
                Text(showcase.title)
                    .font(.system(size: 26, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.paper)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity)

                Text(showcase.subtitle)
                    .font(.system(size: 15, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.paper.opacity(0.7))
                    .multilineTextAlignment(.center)
                    .lineLimit(3)
                    .minimumScaleFactor(0.9)
                    .padding(.horizontal, 8)
            }
            .padding(.horizontal, 28)

            Spacer(minLength: 8)

            visualPlaceholder

            Spacer(minLength: 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .background(Color.black)
    }

    /// Reserved space for future onboarding art (same footprint as the old phone mock).
    private var visualPlaceholder: some View {
        let screenAspect: CGFloat = 551.0 / 1125.0
        let phoneHeight = phoneWidth / screenAspect

        return Color.clear
            .frame(width: phoneWidth, height: phoneHeight)
            .accessibilityHidden(true)
    }
}

// MARK: - Showcase definitions

enum OnboardingShowcases {
    static let liveTracking = OnboardingFeatureShowcase(
        title: "Watch your train move in real time",
        subtitle: "Follow trains on the map with live positions, platform numbers, and minute-by-minute arrivals."
    )

    static let routesMap = OnboardingFeatureShowcase(
        title: "Plan any GO trip in a tap",
        subtitle: "Pick a corridor and see every departure, transfer, and the full line on an interactive map."
    )

    static let widgets = OnboardingFeatureShowcase(
        title: "Your next train, without opening the app",
        subtitle: "Live Activities on the Lock Screen and Dynamic Island, plus Home Screen widgets for your usual ride."
    )
}
