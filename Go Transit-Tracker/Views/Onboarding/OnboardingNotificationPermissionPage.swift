import SwiftUI

//
//  OnboardingNotificationPermissionPage.swift
//  Go Transit-Tracker
//
//  Full-bleed App Store slide (Figma node 664:2092): stacked glass notifications on
//  phones, bell + "Never miss your train" copy baked in. Permission is requested from
//  the floating footer ("Get notified" / "Skip for now").
//

struct OnboardingNotificationPermissionPage: View {
    var isPad = false

    private let bodyCopy =
        "Turn on notifications for delays, platform changes, and reminders before you need to leave."

    @ViewBuilder
    private var content: some View {
        if isPad {
            padLayout
        } else {
            phoneLayout
        }
    }

    /// iPad: a cropped phone peek, headline and copy stacked as one centred column
    /// (the full-bleed phone art would leave a large empty gap on a wide canvas).
    private var padLayout: some View {
        ZStack {
            Color("SplashBackground").ignoresSafeArea()

            VStack(spacing: 28) {
                Image("OnboardingSlideNotifications")
                    .resizable()
                    .scaledToFill()
                    .frame(width: 560, height: 640, alignment: .top)
                    .clipped()
                    .mask(
                        LinearGradient(stops: [
                            .init(color: .black.opacity(0), location: 0),
                            .init(color: .black, location: 0.18),
                            .init(color: .black, location: 0.6),
                            .init(color: .black.opacity(0), location: 1)
                        ], startPoint: .top, endPoint: .bottom)
                    )
                    .accessibilityHidden(true)

                Text("Never miss your train")
                    .font(.system(size: 40, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.paper)
                    .multilineTextAlignment(.center)

                Text(bodyCopy)
                    .font(.system(size: 22, weight: .semibold, design: .rounded))
                    .foregroundStyle(Color.paper.opacity(0.82))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 620)
            }
            .padding(.horizontal, 32)
            // Clears the floating footer (dots + buttons).
            .padding(.bottom, 230)
        }
    }

    private var phoneLayout: some View {
        ZStack(alignment: .bottom) {
            Image("OnboardingSlideNotifications")
                .resizable()
                .scaledToFill()
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .clipped()
                .ignoresSafeArea()
                .accessibilityHidden(true)

            Text(bodyCopy)
                .font(.system(size: 19, weight: .semibold, design: .rounded))
                .foregroundStyle(Color.paper.opacity(0.82))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 32)
                .padding(.bottom, 212)
                .accessibilityAddTraits(.isStaticText)
        }
    }

    var body: some View {
        content
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Never miss your train. \(bodyCopy)")
        .onAppear {
            AppIconManager.shared.refreshCurrentIcon()
        }
    }
}
