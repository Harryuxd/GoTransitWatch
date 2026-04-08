import SwiftUI

struct AdsLabView: View {
    @StateObject private var nativeAdViewModel = NativeAdViewModel()
    @StateObject private var compactNativeAdViewModel = NativeAdViewModel()

    private let previewStyles: [(title: String, subtitle: String, style: AdDisplayStyle)] = [
        ("Adaptive Banner", "Current Map placement behavior sized to the available width.", .adaptive(.map)),
        ("Union Adaptive Banner", "Current Union placement behavior sized to the available width.", .adaptive(.union)),
        ("Standard Banner", "Classic 320 x 50 banner.", .banner),
        ("Large Banner", "Taller 320 x 100 banner.", .largeBanner),
        ("Medium Rectangle", "Square-ish 300 x 250 display unit.", .mediumRectangle),
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Developer ad gallery for previewing common AdMob formats in the current app theme.")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(.secondary)

                    VStack(alignment: .leading, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Flood-It Mock Compact Ad")
                                .font(.system(size: 18, weight: .bold, design: .rounded))
                            Text("Local mock content for layout testing when you want a stable app-style creative instead of Google’s rotating test ad.")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.secondary)
                        }

                        FloodItMockCompactAdCard()
                    }
                    .padding(16)
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))

                    VStack(alignment: .leading, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Native Ad")
                                .font(.system(size: 22, weight: .black, design: .rounded))
                            Text("Live SwiftUI preview using Google’s iOS native test ad unit in debug, with manual reload and event tracking.")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.secondary)
                        }

                        NativeAdPreviewCard(viewModel: nativeAdViewModel)

                        HStack(spacing: 10) {
                            Label("Impressions \(nativeAdViewModel.impressionCount)", systemImage: "eye")
                            Label("Clicks \(nativeAdViewModel.clickCount)", systemImage: "cursorarrow.click")
                        }
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)

                        Button {
                            nativeAdViewModel.refreshAd()
                        } label: {
                            Text("Reload native ad")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(Color("GOGreen"), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(16)
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))

                    VStack(alignment: .leading, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Compact Native Ad")
                                .font(.system(size: 18, weight: .bold, design: .rounded))
                            Text("Live compact native preview using the same Google native test ad, sized closer to a small banner.")
                                .font(.system(size: 13, weight: .medium))
                                .foregroundStyle(.secondary)
                        }

                        CompactNativeAdPreviewCard(viewModel: compactNativeAdViewModel)

                        HStack(spacing: 10) {
                            Label("Impressions \(compactNativeAdViewModel.impressionCount)", systemImage: "eye")
                            Label("Clicks \(compactNativeAdViewModel.clickCount)", systemImage: "cursorarrow.click")
                        }
                        .font(.system(size: 12, weight: .semibold, design: .rounded))
                        .foregroundStyle(.secondary)

                        Button {
                            compactNativeAdViewModel.refreshAd()
                        } label: {
                            Text("Reload compact native ad")
                                .font(.system(size: 15, weight: .bold, design: .rounded))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 14)
                                .background(Color("GOGreen"), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(16)
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))

                    ForEach(previewStyles, id: \.title) { item in
                        VStack(alignment: .leading, spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.title)
                                    .font(.system(size: 18, weight: .bold, design: .rounded))
                                Text(item.subtitle)
                                    .font(.system(size: 13, weight: .medium))
                                    .foregroundStyle(.secondary)
                            }

                            AdMobDisplayView(style: item.style)
                                .frame(maxWidth: .infinity)
                                .frame(height: item.style.previewHeight)
                                .background(Color(UIColor.secondarySystemBackground))
                                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        }
                        .padding(16)
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    }
                }
                .padding(16)
            }
            .background(Color(UIColor.systemGroupedBackground).ignoresSafeArea())
            .navigationTitle("Ads")
        }
    }
}

private struct FloodItMockCompactAdCard: View {
    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.29, green: 0.58, blue: 0.98),
                            Color(red: 0.12, green: 0.78, blue: 0.43)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )
                .frame(width: 60, height: 60)
                .overlay {
                    Text("FI")
                        .font(.system(size: 22, weight: .black, design: .rounded))
                        .foregroundStyle(.white)
                }

            VStack(alignment: .leading, spacing: 3) {
                HStack {
                    Text("Ad")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color("GOGreen"))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .overlay(
                            Capsule(style: .continuous)
                                .stroke(Color("GOGreen"), lineWidth: 1)
                        )
                    Spacer(minLength: 0)
                }

                Text("Flood-It!")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)

                Text("Connect matching colors and flood the whole board in as few moves as possible.")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)

                Text("INSTALL")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 7)
                    .background(Color("GOGreen"), in: Capsule(style: .continuous))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color(UIColor.systemGray5), lineWidth: 1)
        )
        .frame(maxWidth: .infinity)
    }
}
