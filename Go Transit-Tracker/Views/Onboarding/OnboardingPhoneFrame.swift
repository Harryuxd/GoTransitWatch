import SwiftUI

//
//  OnboardingPhoneFrame.swift
//  Go Transit-Tracker
//
//  Presents trimmed in-app screenshots on feature-showcase pages. Default is a
//  simple rounded clip — no faux device bezel (keeps marketing captures clean).
//

struct OnboardingPhoneFrame<Content: View>: View {
    /// Width of the visible screenshot.
    var width: CGFloat = 230
    var cornerRadius: CGFloat = 28
    @ViewBuilder var content: Content

    private var screenAspect: CGFloat { 551.0 / 1125.0 }
    private var screenHeight: CGFloat { width / screenAspect }

    var body: some View {
        content
            .frame(width: width, height: screenHeight)
            .background(Color.black)
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .accessibilityHidden(true)
    }
}
