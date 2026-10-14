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
    private let bodyCopy =
        "Turn on notifications for delays, platform changes, and reminders before you need to leave."

    var body: some View {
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
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityElement(children: .combine)
        .accessibilityLabel("Never miss your train. \(bodyCopy)")
        .onAppear {
            AppIconManager.shared.refreshCurrentIcon()
        }
    }
}
