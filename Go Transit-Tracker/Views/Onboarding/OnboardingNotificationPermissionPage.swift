import SwiftUI

//
//  OnboardingNotificationPermissionPage.swift
//  Go Transit-Tracker
//
//  Notification permission screen modelled on Harry's Figma design (node 287:727):
//  the top of an iPhone bleeds up from the bottom with a green glow filling the
//  screen, and a notification banner "pops out" overlapping the top edge of the
//  device. Headline + supporting copy sit below. The actual permission request is
//  driven from the onboarding footer ("Get notified" / "Skip for now").
//

struct OnboardingNotificationPermissionPage: View {
    @StateObject private var iconManager = AppIconManager.shared

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .top) {
                Color.black.ignoresSafeArea()

                // Phone bleeding off the bottom with a green-glow screen + banner.
                phoneWithGlow(width: min(geo.size.width * 0.72, 300))
                    .frame(maxWidth: .infinity)
                    .padding(.top, 8)

                // Headline anchored to the lower third.
                VStack(spacing: 12) {
                    Spacer()
                    Text("Never miss your train")
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .foregroundStyle(Color.paper)
                        .multilineTextAlignment(.center)

                    Text("Turn on notifications for delays, platform changes, and reminders before you need to leave.")
                        .font(.system(size: 15, weight: .medium, design: .rounded))
                        .foregroundStyle(Color.paper.opacity(0.7))
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 36)
                }
                .padding(.bottom, 8)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black)
        .onAppear {
            iconManager.refreshCurrentIcon()
        }
    }

    private func phoneWithGlow(width: CGFloat) -> some View {
        let height = width * 1.9
        let corner = width * 0.26

        return ZStack(alignment: .top) {
            // Device body — only the top portion is visible; it bleeds down the page.
            RoundedRectangle(cornerRadius: corner, style: .continuous)
                .fill(Color(white: 0.06))
                .overlay(
                    RoundedRectangle(cornerRadius: corner, style: .continuous)
                        .strokeBorder(Color(white: 0.3), lineWidth: 2)
                )
                .overlay(screen(corner: corner))
                .frame(width: width, height: height)

            notificationBanner(width: width * 1.28)
                .offset(y: height * 0.16)
        }
        .frame(height: height * 0.56, alignment: .top)
        .clipped()
    }

    private func screen(corner: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: corner - 6, style: .continuous)
            .fill(Color.black)
            .overlay(
                // Green glow blooming from the upper-center of the screen.
                RadialGradient(
                    colors: [
                        Color(hex: "#4FE08A").opacity(0.95),
                        Color(hex: "#2A9C64").opacity(0.6),
                        Color.black.opacity(0.0)
                    ],
                    center: .init(x: 0.5, y: 0.42),
                    startRadius: 2,
                    endRadius: 190
                )
            )
            .overlay(dynamicIsland, alignment: .top)
            .padding(6)
    }

    private var dynamicIsland: some View {
        Capsule()
            .fill(Color.black)
            .frame(width: 92, height: 26)
            .padding(.top, 12)
    }

    private func notificationBanner(width: CGFloat) -> some View {
        HStack(spacing: 12) {
            Image(iconManager.currentIcon.previewAssetName)
                .resizable()
                .scaledToFill()
                .frame(width: 40, height: 40)
                .clipShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 3) {
                Text("GO Train Watch")
                    .font(.system(size: 15, weight: .bold, design: .rounded))
                    .foregroundStyle(.white)
                Text("Lakeshore West delayed ~6 min")
                    .font(.system(size: 14, weight: .regular, design: .rounded))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(1)
            }

            Spacer(minLength: 0)

            Text("now")
                .font(.system(size: 13, weight: .regular, design: .rounded))
                .foregroundStyle(.white.opacity(0.5))
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(width: width)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(.ultraThinMaterial)
                .environment(\.colorScheme, .dark)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.5), radius: 20, x: 0, y: 12)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Example notification: Lakeshore West delayed about 6 minutes")
    }
}
