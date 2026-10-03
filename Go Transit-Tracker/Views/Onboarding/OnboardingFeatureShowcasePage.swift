import SwiftUI

//
//  OnboardingFeatureShowcasePage.swift
//  Go Transit-Tracker
//
//  A single feature-highlight onboarding page: headline + supporting copy above a
//  phone mock (trimmed in-app screenshot) with floating Dynamic Island pills.
//  Driven by `OnboardingFeatureShowcase` so the three highlight pages (live
//  tracking, routes & map, widgets & Live Activities) share one layout.
//

struct OnboardingFloatingPill: Identifiable {
    let id = UUID()
    let pill: OnboardingDynamicIslandPill
    /// Relative placement over the phone (-0.5…0.5 of the phone's width/height).
    let xOffset: CGFloat
    let yOffset: CGFloat
}

struct OnboardingFeatureShowcase {
    let imageName: String
    let eyebrow: String
    let title: String
    let subtitle: String
    let pills: [OnboardingFloatingPill]
}

struct OnboardingFeatureShowcasePage: View {
    let showcase: OnboardingFeatureShowcase
    private let phoneWidth: CGFloat = 224

    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 0)

            VStack(spacing: 10) {
                Text(showcase.eyebrow.uppercased())
                    .font(.system(size: 13, weight: .bold, design: .rounded))
                    .tracking(1.4)
                    .foregroundStyle(Color.lime)
                    .lineLimit(2)
                    .minimumScaleFactor(0.85)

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

            phoneWithPills

            Spacer(minLength: 4)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
        .background(Color.black)
    }

    private var phoneWithPills: some View {
        let screenAspect: CGFloat = 551.0 / 1125.0
        let phoneHeight = phoneWidth / screenAspect

        return ZStack {
            OnboardingPhoneFrame(width: phoneWidth) {
                Image(showcase.imageName)
                    .resizable()
                    .scaledToFill()
            }

            ForEach(showcase.pills) { floating in
                floating.pill
                    .offset(
                        x: floating.xOffset * phoneWidth,
                        y: floating.yOffset * phoneHeight
                    )
            }
        }
        .frame(width: phoneWidth, height: phoneHeight)
    }
}

// MARK: - Showcase definitions

enum OnboardingShowcases {
    static let liveTracking = OnboardingFeatureShowcase(
        imageName: "OnboardingLiveTracking",
        eyebrow: "Live tracking",
        title: "Watch your train move in real time",
        subtitle: "Follow trains on the map with live positions, platform numbers, and minute-by-minute arrivals.",
        pills: [
            OnboardingFloatingPill(
                pill: OnboardingDynamicIslandPill(style: .arriving, title: "LW to Union", trailing: "3 min"),
                xOffset: -0.18, yOffset: -0.42
            ),
            OnboardingFloatingPill(
                pill: OnboardingDynamicIslandPill(style: .track, title: "Platform", trailing: "12"),
                xOffset: 0.26, yOffset: 0.3
            )
        ]
    )

    static let routesMap = OnboardingFeatureShowcase(
        imageName: "OnboardingRoutesMap",
        eyebrow: "Routes & map",
        title: "Plan any GO trip in a tap",
        subtitle: "Pick a corridor and see every departure, transfer, and the full line on an interactive map.",
        pills: [
            OnboardingFloatingPill(
                pill: OnboardingDynamicIslandPill(style: .onTime, title: "Union → Kitchener"),
                xOffset: 0.1, yOffset: -0.44
            ),
            OnboardingFloatingPill(
                pill: OnboardingDynamicIslandPill(style: .onTime, title: "On time", trailing: "9:42"),
                xOffset: -0.24, yOffset: 0.36
            )
        ]
    )

    static let widgets = OnboardingFeatureShowcase(
        imageName: "OnboardingWidgets",
        eyebrow: "Widgets & Live Activities",
        title: "Your next train, without opening the app",
        subtitle: "Live Activities on the Lock Screen and Dynamic Island, plus Home Screen widgets for your usual ride.",
        pills: [
            OnboardingFloatingPill(
                pill: OnboardingDynamicIslandPill(style: .arriving, title: "Boarding", trailing: "now"),
                xOffset: -0.12, yOffset: -0.43
            ),
            OnboardingFloatingPill(
                pill: OnboardingDynamicIslandPill(style: .delay, title: "Delay", trailing: "+4 min"),
                xOffset: 0.22, yOffset: 0.28
            )
        ]
    )
}
