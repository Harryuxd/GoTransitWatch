import SwiftUI

/// The onboarding lines & stations picker, reopened from Settings.
struct LinesAndStationsSheet: View {
    @EnvironmentObject private var settings: AppSettings
    @Environment(\.dismiss) private var dismiss
    @AppStorage("notifications.serviceAlerts", store: SharedDefaults.userDefaults()) private var serviceAlerts = true

    var body: some View {
        NavigationStack {
            OnboardingFavouritesPage()
                .environmentObject(StationCatalog.shared)
                // The sheet is narrow even on iPad, so use the phone-sized title and width.
                .environment(\.horizontalSizeClass, .compact)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done", systemImage: "checkmark") { dismiss() }
                            .fontWeight(.semibold)
                    }
                }
        }
        .onChange(of: settings.favoriteLineCodes.count + settings.favoriteStationCodes.count) { _, count in
            // Picking something means the rider wants these alerts again.
            if count > 0 { serviceAlerts = true }
        }
    }
}
