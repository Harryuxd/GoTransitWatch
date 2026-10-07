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

                let isPad = width >= 600

                // Tower illustration
                Image("SplashTrain")
                    .resizable()
                    .scaledToFit()
                    .frame(width: isPad ? 90 : 71, height: isPad ? 360 : 288)
                    .position(x: width / 2, y: isPad ? height * 0.62 : height * 0.711)
                    .accessibilityHidden(true)

                // Bottom train & station illustration
                if isPad {
                    // On iPad, maintain the native ~391:107 aspect ratio so the train doesn't stretch across the wide screen,
                    // and fill the base with the matching track bed color (#006847).
                    let bottomHeight: CGFloat = 130
                    let bottomWidth: CGFloat = bottomHeight * (391.0 / 107.0) // ~475pt
                    ZStack(alignment: .bottom) {
                        Color(red: 0.0, green: 0.408, blue: 0.278) // #006847 matching SVG base track
                            .frame(height: 52)

                        Image("SplashBottomIllustration")
                            .resizable()
                            .scaledToFit()
                            .frame(width: bottomWidth, height: bottomHeight)
                    }
                    .frame(maxWidth: .infinity, alignment: .bottom)
                    .position(x: width / 2, y: height - (bottomHeight / 2))
                    .accessibilityHidden(true)
                } else {
                    Image("SplashBottomIllustration")
                        .resizable()
                        .scaledToFill()
                        .frame(width: width + 4, height: 109)
                        .clipped()
                        .position(x: width / 2, y: height - 52.5)
                        .accessibilityHidden(true)
                }

                Text("GO transit watch")
                    .font(.system(size: isPad ? 54 : 48, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.black.opacity(0.22))
                    .position(x: width / 2, y: isPad ? height * 0.38 : height * 0.46)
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
