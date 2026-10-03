//
//  SplashView.swift
//  Go Transit-Tracker
//
//  Brief launch branding — replaces the multi-step onboarding flow.
//

import SwiftUI

/// Shared launch + onboarding welcome art (lime field, train, wordmark, bottom illustration).
struct SplashBrandingLayout: View {
    var body: some View {
        ZStack {
            Color("SplashBackground")

            GeometryReader { proxy in
                let width = proxy.size.width
                let height = proxy.size.height

                Image("SplashTrain")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 71, height: 288)
                    .position(x: width / 2, y: height * 0.711)
                    .accessibilityHidden(true)

                Image("SplashBottomIllustration")
                    .resizable()
                    .scaledToFill()
                    .frame(width: width + 4, height: 109)
                    .clipped()
                    .position(x: width / 2, y: height - 52.5)
                    .accessibilityHidden(true)

                Text("Go Train Watch")
                    .font(.system(size: 48, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.black.opacity(0.22))
                    .position(x: width / 2, y: height * 0.46)
            }
        }
    }
}

struct SplashView: View {
    var body: some View {
        SplashBrandingLayout()
            .ignoresSafeArea()
            .accessibilityElement(children: .combine)
            .accessibilityLabel("\(AppBranding.displayName) loading")
    }
}
