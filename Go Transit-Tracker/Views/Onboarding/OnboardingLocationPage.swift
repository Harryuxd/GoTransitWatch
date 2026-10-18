import CoreLocation
import SwiftUI

//
//  OnboardingLocationPage.swift
//  Go Transit-Tracker
//
//  Location permission page. Explains the (optional) nearby-stations benefit and
//  adapts its copy when the rider has already denied location. The actual request
//  is driven from the onboarding footer.
//

struct OnboardingLocationPage: View {
    let authorizationStatus: CLAuthorizationStatus
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    private var isPad: Bool { isPadRegularLayout(horizontalSizeClass) }

    private var isLocationDenied: Bool {
        authorizationStatus == .denied || authorizationStatus == .restricted
    }

    private var isLocationAuthorized: Bool {
        switch authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            return true
        default:
            return false
        }
    }

    var body: some View {
        VStack(spacing: 24) {
            Spacer(minLength: 0)

            radar
                .frame(width: isPad ? 200 : 160, height: isPad ? 200 : 160)

            VStack(spacing: 12) {
                Text(locationTitle)
                    .font(.system(size: isPad ? 38 : 30, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.paper)
                    .multilineTextAlignment(.center)

                Text(copy)
                    .font(.system(size: isPad ? 19 : 15, weight: .medium, design: .rounded))
                    .foregroundStyle(Color.paper.opacity(0.7))
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 36)
                    .frame(maxWidth: isPad ? 560 : .infinity)
            }

            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
        .padding(.bottom, 8)
        .background(Color.clear)
    }

    private var locationTitle: String {
        if isLocationDenied { return "Location is off" }
        if isLocationAuthorized { return "You're all set" }
        return "Stations near you"
    }

    private var copy: String {
        if isLocationDenied {
            return "No problem, you can pick stations manually. Schedules, maps, and alerts all work without location. Turn it on any time in Settings."
        }
        if isLocationAuthorized {
            return "Location is already on: we'll suggest nearby GO stations when you plan a trip. Tap Continue when you're ready."
        }
        return "We'll suggest the closest GO station so your next train is one tap away. Location is optional and only used for nearby suggestions."
    }

    private var radar: some View {
        ZStack {
            Circle()
                .stroke(Color.paper.opacity(0.18), lineWidth: 2)
            Circle()
                .stroke(Color.paper.opacity(0.14), lineWidth: 2)
                .scaleEffect(0.62)
            Circle()
                .stroke(Color.paper.opacity(0.1), lineWidth: 2)
                .scaleEffect(0.3)

            Circle()
                .fill(Color.lime)
                .frame(width: 42, height: 42)
                .overlay(
                    Image(systemName: isLocationDenied ? "location.slash.fill" : "location.fill")
                        .font(.system(size: 18, weight: .bold))
                        .foregroundStyle(Color.contrastTextOnLime)
                )
                .shadow(color: Color.lime.opacity(0.5), radius: 16)
        }
        .accessibilityHidden(true)
    }
}
