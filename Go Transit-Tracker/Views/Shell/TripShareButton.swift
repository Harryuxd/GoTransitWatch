import SwiftUI

/// The attachment is a URL. The preview image is share-sheet metadata, not a second photo attachment.
struct TripShareButton<Content: View>: View {
    let trip: GoViewModel.GoTrip
    let from: GOStation
    let to: GOStation
    let depart: Date
    let arrive: Date
    @ViewBuilder let label: () -> Content

    private var url: URL { TripShareLink.url(from: from, to: to, trip: trip, depart: depart, arrive: arrive) }
    private var title: String { "\(from.displayName) → \(to.displayName)" }

    var body: some View {
        // Same still as the link preview crawlers get (`site/web/assets/og-trip-share.png`).
        ShareLink(item: url, subject: Text(title), message: Text(title),
                  preview: SharePreview(title, image: Image("SharePreviewTrain")), label: label)
            .simultaneousGesture(
                TapGesture().onEnded {
                    AppStoreReviewPromptCoordinator.shared.registerTripShared()
                }
            )
            .accessibilityLabel("Share trip")
    }
}
